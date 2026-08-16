"""Database engine and session handling."""

from collections.abc import Generator

from sqlalchemy import create_engine, text
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.config import settings

if settings.database_url.startswith("sqlite"):
    # Used by the test suite only. SQLite rejects the pooling arguments below,
    # and an in-memory database needs StaticPool to survive across sessions.
    from sqlalchemy.pool import StaticPool

    engine = create_engine(
        settings.database_url,
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
        echo=False,
    )
else:
    engine = create_engine(
        settings.database_url,
        # MySQL closes idle connections after wait_timeout, which defaults to
        # 8 hours (and is often far lower on managed instances such as RDS).
        # A pooled connection that MySQL has already dropped produces the
        # classic "MySQL server has gone away" error on the next request.
        #
        # pool_pre_ping tests a connection before handing it out, and
        # pool_recycle retires connections before MySQL's timeout can reach
        # them. Both are needed: pre_ping catches unexpected drops, recycle
        # prevents the predictable ones.
        pool_pre_ping=True,
        pool_recycle=1800,
        pool_size=5,
        max_overflow=10,
        echo=False,
    )

SessionLocal = sessionmaker(bind=engine, autocommit=False, autoflush=False)


class Base(DeclarativeBase):
    """Declarative base for all ORM models."""


def get_db() -> Generator[Session, None, None]:
    """FastAPI dependency that yields a session and always closes it."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def check_database() -> bool:
    """Return True if the database answers a trivial query.

    Kept deliberately cheap: the readiness probe calls this every few seconds
    against every instance, so it must never touch application tables.
    """
    try:
        with engine.connect() as connection:
            connection.execute(text("SELECT 1"))
        return True
    except Exception:
        return False
