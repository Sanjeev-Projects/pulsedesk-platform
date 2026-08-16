"""Prometheus instrumentation.

Two families of metric live here and it is worth being clear about the split,
because it is the thing most portfolio projects get wrong.

RED metrics (Rate, Errors, Duration) describe the *service*. They answer
"is the API healthy?" and they are what alerts fire on.

Business metrics describe the *domain*. They answer "how is on-call going?".
These are what make a Grafana dashboard worth looking at rather than four
identical latency graphs.
"""

import time

from prometheus_client import Counter, Gauge, Histogram
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request

# --- RED metrics ---------------------------------------------------------

http_requests_total = Counter(
    "http_requests_total",
    "Total HTTP requests processed.",
    ["method", "path", "status"],
)

http_request_duration_seconds = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds.",
    ["method", "path"],
    # Buckets chosen around the SLO (95% of reads under 250ms). Default
    # buckets bunch up in the wrong place for a small JSON API and make the
    # p95 line useless.
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0),
)

# --- Business metrics ----------------------------------------------------

incidents_created_total = Counter(
    "incidents_created_total",
    "Incidents opened, by severity and service.",
    ["severity", "service"],
)

incidents_resolved_total = Counter(
    "incidents_resolved_total",
    "Incidents moved to resolved, by severity.",
    ["severity"],
)

incidents_open = Gauge(
    "incidents_open",
    "Incidents not yet resolved, by severity.",
    ["severity"],
)

incident_resolution_seconds = Histogram(
    "incident_resolution_seconds",
    "Time from open to resolved.",
    ["severity"],
    # Minutes to a full day. MTTR is measured in minutes and hours, not
    # milliseconds, so the default buckets are meaningless here.
    buckets=(60, 300, 900, 1800, 3600, 7200, 21600, 43200, 86400),
)


class MetricsMiddleware(BaseHTTPMiddleware):
    """Record RED metrics for every request."""

    async def dispatch(self, request: Request, call_next):
        # Use the route template ("/api/incidents/{incident_id}") rather than
        # the raw URL. Recording the raw path would create a new time series
        # per incident ID, which is the classic way to melt a Prometheus.
        start = time.perf_counter()
        response = await call_next(request)
        elapsed = time.perf_counter() - start

        route = request.scope.get("route")
        path = getattr(route, "path", "unmatched")

        http_requests_total.labels(
            method=request.method, path=path, status=str(response.status_code)
        ).inc()
        http_request_duration_seconds.labels(
            method=request.method, path=path
        ).observe(elapsed)

        return response
