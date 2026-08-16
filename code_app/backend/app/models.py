"""ORM models."""

import enum
import uuid
from datetime import datetime, timezone

from sqlalchemy import DateTime, Enum, Index, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base


class Severity(str, enum.Enum):
    """Incident severity, following the common SEV1-SEV4 convention."""

    SEV1 = "SEV1"  # Full outage, customers blocked, all hands
    SEV2 = "SEV2"  # Major degradation, needs immediate attention
    SEV3 = "SEV3"  # Partial or single-tenant impact
    SEV4 = "SEV4"  # Minor, cosmetic or internal only


class Status(str, enum.Enum):
    """Where an incident sits in its lifecycle."""

    OPEN = "open"
    INVESTIGATING = "investigating"
    MONITORING = "monitoring"
    RESOLVED = "resolved"


def utcnow() -> datetime:
    """Current UTC time as a naive datetime.

    MySQL's DATETIME type stores no timezone information whatsoever. Writing a
    timezone-aware datetime to it silently discards the offset, which means a
    server running in a non-UTC timezone corrupts every timestamp in a way
    that only shows up months later in duration calculations.

    The rule this codebase follows: everything is UTC, stored naive, and
    re-labelled as UTC on the way out (see schemas.py). Timezone conversion
    for display is the browser's job, not the database's.
    """
    return datetime.now(timezone.utc).replace(tzinfo=None)


class Incident(Base):
    __tablename__ = "incidents"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    # Human-readable reference, e.g. INC-0042. This is what people quote to
    # each other in chat; the UUID is for machines.
    reference: Mapped[str] = mapped_column(String(16), unique=True, index=True)

    title: Mapped[str] = mapped_column(String(200), nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)

    service: Mapped[str] = mapped_column(String(100), nullable=False, index=True)
    severity: Mapped[Severity] = mapped_column(
        Enum(Severity, name="severity"), nullable=False, index=True
    )
    status: Mapped[Status] = mapped_column(
        Enum(Status, name="status"), nullable=False, default=Status.OPEN, index=True
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime, default=utcnow, nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=utcnow, onupdate=utcnow, nullable=False
    )
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    __table_args__ = (
        # The default view is "open incidents, worst first". This composite
        # index keeps that query off a full table scan.
        Index("ix_incidents_status_severity", "status", "severity"),
        {"mysql_engine": "InnoDB", "mysql_charset": "utf8mb4"},
    )

    @property
    def duration_seconds(self) -> float | None:
        """Time from declaration to resolution. Feeds the MTTR figure."""
        if self.resolved_at is None:
            return None
        return (self.resolved_at - self.created_at).total_seconds()
