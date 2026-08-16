"""PulseDesk API — incident management service."""

import json
import logging
import sys
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, HTTPException, Query, Response, status
from fastapi.middleware.cors import CORSMiddleware
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from sqlalchemy.orm import Session

from app import crud
from app.config import settings
from app.database import Base, SessionLocal, check_database, engine, get_db
from app.metrics import MetricsMiddleware
from app.models import Status
from app.schemas import (
    HealthOut,
    IncidentCreate,
    IncidentOut,
    IncidentStats,
    IncidentUpdate,
)


class JsonFormatter(logging.Formatter):
    """Emit one JSON object per line.

    Loki, CloudWatch and Elasticsearch index structured fields directly.
    Plain-text logs force a brittle regex parser later, so the small cost of
    structuring them now pays for itself the first time these are queried
    during a real incident.
    """

    def format(self, record: logging.LogRecord) -> str:
        payload = {
            "timestamp": self.formatTime(record, "%Y-%m-%dT%H:%M:%S%z"),
            "level": record.levelname,
            "logger": record.name,
            "message": record.getMessage(),
            "service": settings.app_name,
            "environment": settings.environment,
            "version": settings.git_sha,
        }
        for key in ("reference", "severity", "incident_status"):
            if hasattr(record, key):
                payload[key] = getattr(record, key)
        if record.exc_info:
            payload["exception"] = self.formatException(record.exc_info)
        return json.dumps(payload)


_handler = logging.StreamHandler(sys.stdout)
_handler.setFormatter(JsonFormatter())
logging.basicConfig(level=settings.log_level, handlers=[_handler], force=True)
logger = logging.getLogger("pulsedesk")


@asynccontextmanager
async def lifespan(app: FastAPI):
    # create_all is acceptable for a demo. Anything real needs Alembic
    # migrations run as a separate step so schema changes are versioned,
    # reviewable and reversible.
    Base.metadata.create_all(bind=engine)

    db = SessionLocal()
    try:
        crud.sync_open_gauge(db)
    finally:
        db.close()

    logger.info("Application started")
    yield
    logger.info("Application shutting down")


app = FastAPI(
    title=f"{settings.app_name} API",
    description="Incident management service.",
    version="1.0.0",
    lifespan=lifespan,
    # Interactive docs are useful in a portfolio and an information leak in
    # production, so they switch themselves off there.
    docs_url=None if settings.is_production else "/docs",
    redoc_url=None,
)

app.add_middleware(MetricsMiddleware)
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["*"],
)


# --- Operational endpoints ----------------------------------------------
@app.get("/healthz", response_model=HealthOut, tags=["ops"])
def liveness() -> HealthOut:
    """Liveness probe.

    Deliberately does NOT check the database. Liveness answers "is this
    process wedged and in need of a restart?". If it also checked MySQL, a
    brief database blip would restart every healthy instance simultaneously
    and turn a minor problem into a full outage.
    """
    return HealthOut(
        status="ok",
        service=settings.app_name,
        environment=settings.environment,
        version=settings.git_sha,
    )


@app.get("/readyz", tags=["ops"])
def readiness(response: Response) -> dict:
    """Readiness probe.

    This one does check the database, because an instance that cannot reach
    MySQL should be taken out of the load balancer without being killed — it
    can recover on its own once the database returns.
    """
    db_ok = check_database()
    if not db_ok:
        response.status_code = status.HTTP_503_SERVICE_UNAVAILABLE
        logger.warning("Readiness check failed: database unreachable")
    return {"ready": db_ok, "checks": {"database": "ok" if db_ok else "unreachable"}}


@app.get("/metrics", tags=["ops"])
def prometheus_metrics() -> Response:
    """Prometheus scrape endpoint."""
    return Response(content=generate_latest(), media_type=CONTENT_TYPE_LATEST)


# --- Incident API --------------------------------------------------------
@app.get("/api/incidents", response_model=list[IncidentOut], tags=["incidents"])
def list_incidents(
    incident_status: Status | None = Query(default=None, alias="status"),
    service: str | None = Query(default=None),
    limit: int = Query(default=100, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
):
    return crud.list_incidents(
        db, status=incident_status, service=service, limit=limit, offset=offset
    )


@app.get("/api/incidents/stats", response_model=IncidentStats, tags=["incidents"])
def incident_stats(db: Session = Depends(get_db)):
    # Declared before /{incident_id} so the literal path wins the route match.
    return crud.get_stats(db)


@app.post(
    "/api/incidents",
    response_model=IncidentOut,
    status_code=status.HTTP_201_CREATED,
    tags=["incidents"],
)
def create_incident(payload: IncidentCreate, db: Session = Depends(get_db)):
    incident = crud.create_incident(db, payload)
    logger.info(
        "Incident declared",
        extra={"reference": incident.reference, "severity": incident.severity.value},
    )
    return incident


@app.get("/api/incidents/{incident_id}", response_model=IncidentOut, tags=["incidents"])
def get_incident(incident_id: str, db: Session = Depends(get_db)):
    incident = crud.get_incident(db, incident_id)
    if incident is None:
        raise HTTPException(status_code=404, detail="Incident not found")
    return incident


@app.patch(
    "/api/incidents/{incident_id}", response_model=IncidentOut, tags=["incidents"]
)
def update_incident(
    incident_id: str, payload: IncidentUpdate, db: Session = Depends(get_db)
):
    incident = crud.get_incident(db, incident_id)
    if incident is None:
        raise HTTPException(status_code=404, detail="Incident not found")
    updated = crud.update_incident(db, incident, payload)
    logger.info(
        "Incident updated",
        extra={
            "reference": updated.reference,
            "incident_status": updated.status.value,
        },
    )
    return updated


@app.delete(
    "/api/incidents/{incident_id}",
    status_code=status.HTTP_204_NO_CONTENT,
    tags=["incidents"],
)
def delete_incident(incident_id: str, db: Session = Depends(get_db)):
    incident = crud.get_incident(db, incident_id)
    if incident is None:
        raise HTTPException(status_code=404, detail="Incident not found")
    crud.delete_incident(db, incident)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
