"""Request and response schemas.

Kept separate from the ORM models on purpose. The database schema and the
public API contract change for different reasons and at different rates;
coupling them turns every column rename into a breaking API change.
"""

from datetime import datetime, timezone

from pydantic import BaseModel, ConfigDict, Field, field_serializer

from app.models import Severity, Status


class IncidentCreate(BaseModel):
    title: str = Field(min_length=3, max_length=200)
    description: str | None = Field(default=None, max_length=5000)
    service: str = Field(min_length=1, max_length=100)
    severity: Severity


class IncidentUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=3, max_length=200)
    description: str | None = Field(default=None, max_length=5000)
    severity: Severity | None = None
    status: Status | None = None


class IncidentOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    reference: str
    title: str
    description: str | None
    service: str
    severity: Severity
    status: Status
    created_at: datetime
    updated_at: datetime
    resolved_at: datetime | None
    duration_seconds: float | None

    @field_serializer("created_at", "updated_at", "resolved_at")
    def serialize_as_utc(self, value: datetime | None) -> str | None:
        """Emit timestamps with an explicit UTC offset.

        MySQL hands back naive datetimes. Serialised as-is they arrive in the
        browser without a timezone, and JavaScript's Date constructor then
        interprets them as *local* time. For a user in London during BST that
        makes every incident appear an hour in the future and every live
        duration counter run backwards.

        Attaching the offset here is a one-line fix for a bug that is
        genuinely unpleasant to track down from the frontend.
        """
        if value is None:
            return None
        if value.tzinfo is None:
            value = value.replace(tzinfo=timezone.utc)
        return value.isoformat()


class IncidentStats(BaseModel):
    """Aggregates for the dashboard header."""

    total: int
    open: int
    resolved: int
    by_severity: dict[str, int]
    mttr_seconds: float | None


class HealthOut(BaseModel):
    status: str
    service: str
    environment: str
    version: str
