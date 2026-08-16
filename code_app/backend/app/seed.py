"""Populate the database with realistic demo data.

Run once after the stack is up:

    docker compose exec backend python -m app.seed

An empty incident list makes screenshots look broken rather than clean, and a
populated dashboard is what makes the metrics and MTTR figures meaningful.

Incidents are spread across the past two weeks with a mix of severities and
statuses, and resolved ones get plausible resolution times so the MTTR figure
is believable rather than uniform.
"""

import random
from datetime import timedelta

from app.database import Base, SessionLocal, engine
from app.models import Incident, Severity, Status, utcnow

# (title, service, severity, hours_ago, resolved_after_minutes or None)
SEED_DATA = [
    # --- Currently open -------------------------------------------------
    (
        "Checkout API returning intermittent 502s",
        "checkout-api",
        Severity.SEV1,
        0.4,
        None,
    ),
    (
        "Search latency above SLO on the product index",
        "search-api",
        Severity.SEV2,
        1.5,
        None,
    ),
    (
        "Image thumbnails failing to render on category pages",
        "media-service",
        Severity.SEV3,
        4,
        None,
    ),
    (
        "Staging deploy pipeline flaky on the integration stage",
        "ci-platform",
        Severity.SEV4,
        9,
        None,
    ),
    # --- Resolved -------------------------------------------------------
    (
        "Payment webhook backlog after upstream provider outage",
        "payments",
        Severity.SEV1,
        26,
        95,
    ),
    (
        "Cart contents lost for a subset of logged-in users",
        "cart-service",
        Severity.SEV1,
        52,
        140,
    ),
    (
        "Recommendation service memory pressure causing restarts",
        "recommendation",
        Severity.SEV2,
        30,
        75,
    ),
    (
        "Elevated 5xx rate from the currency conversion endpoint",
        "currency-api",
        Severity.SEV2,
        74,
        48,
    ),
    (
        "Read replica lag exceeding 30 seconds",
        "postgres-primary",
        Severity.SEV2,
        98,
        62,
    ),
    (
        "TLS certificate approaching expiry on the public ingress",
        "ingress",
        Severity.SEV3,
        120,
        35,
    ),
    (
        "Order confirmation emails delayed in the queue",
        "notification-service",
        Severity.SEV3,
        145,
        28,
    ),
    (
        "Grafana dashboard showing stale data after collector restart",
        "observability",
        Severity.SEV3,
        168,
        22,
    ),
    (
        "Log volume spike from a debug flag left enabled in production",
        "auth-service",
        Severity.SEV4,
        190,
        18,
    ),
    (
        "Intermittent DNS resolution failures inside the cluster",
        "platform",
        Severity.SEV2,
        215,
        88,
    ),
    (
        "Stock levels out of sync between warehouse and storefront",
        "inventory-service",
        Severity.SEV2,
        240,
        110,
    ),
    (
        "Slow query on the order history endpoint after an index change",
        "orders-api",
        Severity.SEV3,
        265,
        41,
    ),
    (
        "Feature flag evaluation timing out under load",
        "flagd",
        Severity.SEV3,
        290,
        26,
    ),
    (
        "Node pool scaled down too aggressively during a traffic spike",
        "platform",
        Severity.SEV1,
        310,
        125,
    ),
]

DESCRIPTIONS = [
    "Error rate crossed the alert threshold. Investigating upstream dependency.",
    "Detected by SLO burn-rate alert. Runbook followed, cause narrowed to a recent deploy.",
    "Reported by on-call after dashboard anomaly. No customer complaints yet.",
    "Traced to a configuration change merged earlier today. Rollback in progress.",
    "Resource limits reached under peak load. Scaled horizontally as a mitigation.",
    None,
]


def seed() -> None:
    Base.metadata.create_all(bind=engine)
    db = SessionLocal()

    try:
        existing = db.query(Incident).count()
        if existing:
            print(f"Database already contains {existing} incidents. Skipping.")
            print("To reseed, drop the table first or use a fresh volume.")
            return

        now = utcnow()
        created = 0

        for index, (title, service, severity, hours_ago, resolve_mins) in enumerate(
            SEED_DATA, start=1
        ):
            created_at = now - timedelta(hours=hours_ago)

            if resolve_mins is None:
                # Still open. Vary the status so the ledger is not uniformly
                # "open" — mid-lifecycle states are the realistic case.
                status = random.choice(
                    [Status.OPEN, Status.INVESTIGATING, Status.MONITORING]
                )
                resolved_at = None
            else:
                status = Status.RESOLVED
                resolved_at = created_at + timedelta(minutes=resolve_mins)

            incident = Incident(
                reference=f"INC-{index:04d}",
                title=title,
                description=random.choice(DESCRIPTIONS),
                service=service,
                severity=severity,
                status=status,
                created_at=created_at,
                updated_at=resolved_at or created_at,
                resolved_at=resolved_at,
            )
            db.add(incident)
            created += 1

        db.commit()
        print(f"Seeded {created} incidents.")
        print(f"  Open:     {sum(1 for r in SEED_DATA if r[4] is None)}")
        print(f"  Resolved: {sum(1 for r in SEED_DATA if r[4] is not None)}")

    finally:
        db.close()


if __name__ == "__main__":
    seed()
