"""API tests.

These run against SQLite in-memory so CI needs no database service and the
suite finishes in under a second.

The trade-off is explicit: MySQL-specific behaviour is not covered here. The
query layer avoids MySQL-only syntax precisely so that this substitution is
valid, but connection pooling, ENUM storage and DATETIME precision differ
between the two engines and should be covered by a smoke test against a real
MySQL instance after deployment.
"""

import os

os.environ["DATABASE_URL"] = "sqlite+pysqlite:///:memory:"
os.environ["ENVIRONMENT"] = "test"

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.database import Base, engine  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture(autouse=True)
def clean_database():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    yield


@pytest.fixture
def client():
    with TestClient(app) as test_client:
        yield test_client


def _payload(**overrides):
    base = {
        "title": "Checkout API returning 502s",
        "description": "Elevated error rate from the payments upstream.",
        "service": "checkout-api",
        "severity": "SEV2",
    }
    base.update(overrides)
    return base


# --- Operational endpoints ----------------------------------------------
def test_liveness_returns_ok(client):
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_readiness_reports_database_reachable(client):
    response = client.get("/readyz")
    assert response.status_code == 200
    assert response.json()["ready"] is True


def test_metrics_endpoint_exposes_prometheus_format(client):
    client.post("/api/incidents", json=_payload())
    response = client.get("/metrics")
    assert response.status_code == 200
    assert "incidents_created_total" in response.text


# --- Incident lifecycle --------------------------------------------------
def test_declare_assigns_reference_and_opens_incident(client):
    response = client.post("/api/incidents", json=_payload())
    assert response.status_code == 201

    body = response.json()
    assert body["reference"] == "INC-0001"
    assert body["status"] == "open"
    assert body["resolved_at"] is None


def test_references_increment(client):
    client.post("/api/incidents", json=_payload())
    second = client.post("/api/incidents", json=_payload()).json()
    assert second["reference"] == "INC-0002"


def test_timestamps_are_serialised_with_utc_offset(client):
    """Without an explicit offset the browser reads these as local time."""
    body = client.post("/api/incidents", json=_payload()).json()
    assert body["created_at"].endswith("+00:00")


def test_declare_rejects_short_title(client):
    assert client.post("/api/incidents", json=_payload(title="x")).status_code == 422


def test_declare_rejects_unknown_severity(client):
    response = client.post("/api/incidents", json=_payload(severity="SEV9"))
    assert response.status_code == 422


def test_resolving_stamps_time_and_duration(client):
    created = client.post("/api/incidents", json=_payload()).json()

    response = client.patch(
        f"/api/incidents/{created['id']}", json={"status": "resolved"}
    )
    assert response.status_code == 200

    body = response.json()
    assert body["resolved_at"] is not None
    assert body["duration_seconds"] is not None


def test_list_filters_by_status(client):
    first = client.post("/api/incidents", json=_payload()).json()
    client.post("/api/incidents", json=_payload(title="Search latency spike"))
    client.patch(f"/api/incidents/{first['id']}", json={"status": "resolved"})

    open_incidents = client.get("/api/incidents?status=open").json()
    assert len(open_incidents) == 1
    assert open_incidents[0]["title"] == "Search latency spike"


def test_list_filters_by_service(client):
    client.post("/api/incidents", json=_payload(service="checkout-api"))
    client.post("/api/incidents", json=_payload(service="search-api"))

    results = client.get("/api/incidents?service=search-api").json()
    assert len(results) == 1


def test_list_orders_worst_severity_first(client):
    client.post("/api/incidents", json=_payload(severity="SEV4"))
    client.post("/api/incidents", json=_payload(severity="SEV1"))

    assert client.get("/api/incidents").json()[0]["severity"] == "SEV1"


def test_get_missing_incident_returns_404(client):
    assert client.get("/api/incidents/does-not-exist").status_code == 404


def test_delete_removes_incident(client):
    created = client.post("/api/incidents", json=_payload()).json()

    assert client.delete(f"/api/incidents/{created['id']}").status_code == 204
    assert client.get(f"/api/incidents/{created['id']}").status_code == 404


def test_stats_counts_open_and_resolved(client):
    first = client.post("/api/incidents", json=_payload(severity="SEV1")).json()
    client.post("/api/incidents", json=_payload(severity="SEV3"))
    client.patch(f"/api/incidents/{first['id']}", json={"status": "resolved"})

    stats = client.get("/api/incidents/stats").json()
    assert stats["total"] == 2
    assert stats["open"] == 1
    assert stats["resolved"] == 1
    assert stats["by_severity"]["SEV3"] == 1
    assert stats["mttr_seconds"] is not None
