"""Data access layer.

Route handlers stay thin and delegate here, which keeps the query logic
testable without starting a web server.
"""

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app import metrics
from app.models import Incident, Severity, Status, utcnow
from app.schemas import IncidentCreate, IncidentUpdate


def _next_reference(db: Session) -> str:
    """Generate the next human-readable reference, e.g. INC-0042.

    Derived from the highest existing reference rather than a row count, so
    deleting an incident does not cause the next one to reuse a number that
    has already been quoted in a chat thread or a postmortem.

    Known limitation: two simultaneous writes can still read the same maximum
    and collide on the unique constraint. A MySQL AUTO_INCREMENT column is the
    correct fix. Left documented rather than hidden because it is a realistic
    example of an accepted trade-off, and interviewers ask about exactly this.
    """
    highest = db.scalar(select(func.max(Incident.reference)))
    if not highest:
        return "INC-0001"
    return f"INC-{int(highest.split('-')[1]) + 1:04d}"


def list_incidents(
    db: Session,
    status: Status | None = None,
    service: str | None = None,
    limit: int = 100,
    offset: int = 0,
) -> list[Incident]:
    stmt = select(Incident)
    if status is not None:
        stmt = stmt.where(Incident.status == status)
    if service:
        stmt = stmt.where(Incident.service == service)
    # Worst first, then newest: the order an on-call engineer wants to read.
    stmt = stmt.order_by(Incident.severity.asc(), Incident.created_at.desc())
    return list(db.scalars(stmt.limit(limit).offset(offset)).all())


def get_incident(db: Session, incident_id: str) -> Incident | None:
    return db.get(Incident, incident_id)


def create_incident(db: Session, payload: IncidentCreate) -> Incident:
    incident = Incident(
        reference=_next_reference(db),
        title=payload.title,
        description=payload.description,
        service=payload.service,
        severity=payload.severity,
        status=Status.OPEN,
    )
    db.add(incident)
    db.commit()
    db.refresh(incident)

    metrics.incidents_created_total.labels(
        severity=incident.severity.value, service=incident.service
    ).inc()
    metrics.incidents_open.labels(severity=incident.severity.value).inc()
    return incident


def update_incident(
    db: Session, incident: Incident, payload: IncidentUpdate
) -> Incident:
    was_open = incident.status != Status.RESOLVED
    old_severity = incident.severity

    for field, value in payload.model_dump(exclude_unset=True).items():
        setattr(incident, field, value)

    now_resolved = was_open and incident.status == Status.RESOLVED
    if now_resolved:
        incident.resolved_at = utcnow()

    db.commit()
    db.refresh(incident)

    if now_resolved:
        metrics.incidents_open.labels(severity=old_severity.value).dec()
        metrics.incidents_resolved_total.labels(severity=incident.severity.value).inc()
        if incident.duration_seconds is not None:
            metrics.incident_resolution_seconds.labels(
                severity=incident.severity.value
            ).observe(incident.duration_seconds)
    elif was_open and old_severity != incident.severity:
        # Severity was changed on a still-open incident: move the gauge across
        # so the per-severity counts stay correct.
        metrics.incidents_open.labels(severity=old_severity.value).dec()
        metrics.incidents_open.labels(severity=incident.severity.value).inc()

    return incident


def delete_incident(db: Session, incident: Incident) -> None:
    if incident.status != Status.RESOLVED:
        metrics.incidents_open.labels(severity=incident.severity.value).dec()
    db.delete(incident)
    db.commit()


def get_stats(db: Session) -> dict:
    total = db.scalar(select(func.count()).select_from(Incident)) or 0
    resolved = (
        db.scalar(
            select(func.count())
            .select_from(Incident)
            .where(Incident.status == Status.RESOLVED)
        )
        or 0
    )

    by_severity: dict[str, int] = {s.value: 0 for s in Severity}
    rows = db.execute(
        select(Incident.severity, func.count())
        .where(Incident.status != Status.RESOLVED)
        .group_by(Incident.severity)
    ).all()
    for severity, count in rows:
        by_severity[severity.value] = count

    # Mean time to resolution.
    #
    # Only the two timestamp columns are selected, and the average is taken in
    # Python. MySQL's TIMESTAMPDIFF would be faster, but its syntax differs
    # from SQLite's, which would mean the test suite exercised a different
    # code path from production. At this scale the portability is worth more
    # than the speed; past roughly 100k resolved rows this belongs in a view.
    resolved_times = db.execute(
        select(Incident.created_at, Incident.resolved_at).where(
            Incident.resolved_at.is_not(None)
        )
    ).all()

    mttr: float | None = None
    if resolved_times:
        durations = [
            (finished - started).total_seconds() for started, finished in resolved_times
        ]
        mttr = sum(durations) / len(durations)

    return {
        "total": total,
        "open": total - resolved,
        "resolved": resolved,
        "by_severity": by_severity,
        "mttr_seconds": mttr,
    }


def sync_open_gauge(db: Session) -> None:
    """Rebuild the open-incidents gauge from the database.

    Counters survive restarts because Prometheus handles resets, but a Gauge
    starts at zero in a fresh process. Without this, every deployment would
    silently corrupt the open-incident count until the next resolve. Called
    once on startup.
    """
    for severity in Severity:
        metrics.incidents_open.labels(severity=severity.value).set(0)

    rows = db.execute(
        select(Incident.severity, func.count())
        .where(Incident.status != Status.RESOLVED)
        .group_by(Incident.severity)
    ).all()
    for severity, count in rows:
        metrics.incidents_open.labels(severity=severity.value).set(count)
