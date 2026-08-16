"""Application configuration.

Every setting comes from an environment variable. Nothing is hardcoded and
nothing is read from a config file on disk, so the same build runs unchanged
in development, staging and production.
"""

import os
from urllib.parse import quote_plus


class Settings:
    def __init__(self) -> None:
        # --- MySQL ----------------------------------------------------------
        self.mysql_user: str = os.getenv("MYSQL_USER", "pulsedesk")
        self.mysql_password: str = os.getenv("MYSQL_PASSWORD", "changeme")
        self.mysql_host: str = os.getenv("MYSQL_HOST", "localhost")
        self.mysql_port: str = os.getenv("MYSQL_PORT", "3306")
        self.mysql_db: str = os.getenv("MYSQL_DATABASE", "pulsedesk")

        # A full DATABASE_URL wins if supplied; that is how a Kubernetes Secret
        # or an RDS connection string would normally arrive.
        #
        # The password is URL-encoded because MySQL passwords frequently
        # contain @ / # / : characters, all of which have meaning inside a
        # connection URI and would otherwise silently truncate it.
        self.database_url: str = os.getenv("DATABASE_URL") or (
            f"mysql+pymysql://{self.mysql_user}:{quote_plus(self.mysql_password)}"
            f"@{self.mysql_host}:{self.mysql_port}/{self.mysql_db}"
            "?charset=utf8mb4"
        )

        # --- Application ----------------------------------------------------
        self.app_name: str = os.getenv("APP_NAME", "PulseDesk")
        self.environment: str = os.getenv("ENVIRONMENT", "development")
        self.log_level: str = os.getenv("LOG_LEVEL", "INFO").upper()

        # Injected at build time so a running instance can prove which commit
        # it is. Surfaced in /healthz and shown in the UI header.
        self.git_sha: str = os.getenv("GIT_SHA", "local")

        # --- CORS -----------------------------------------------------------
        # The Vite dev server runs on a different port from the API, so the
        # browser treats it as cross-origin during development.
        raw_origins = os.getenv("CORS_ORIGINS", "http://localhost:5173")
        self.cors_origins: list[str] = [
            origin.strip() for origin in raw_origins.split(",") if origin.strip()
        ]

    @property
    def is_production(self) -> bool:
        return self.environment.lower() in {"production", "prod"}


settings = Settings()
