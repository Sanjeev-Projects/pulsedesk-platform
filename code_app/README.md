# PulseDesk

**A three-tier incident management (ITSM) web application** — React single-page
console, Python REST API, MySQL database.

Built as the workload for a production-shaped platform. The application is
deliberately small; the engineering is in how it is structured, containerised,
observed and operated.

---

## Stack

| Layer | Technology |
|---|---|
| Frontend | React 18, Vite 6, no UI framework |
| Backend | Python 3.12, FastAPI, SQLAlchemy 2.0 |
| Database | MySQL 8.4 (PyMySQL driver) |
| Web server | nginx (unprivileged) |
| Metrics | Prometheus client |
| Local orchestration | Docker Compose |

The API is **stateless** — no sessions, no local files, no in-process cache.
Every instance is interchangeable, which is what makes horizontal scaling and
rolling deployments work without sticky sessions.

```
Browser ──▶ nginx ──┬──▶ static React bundle
                    └──▶ /api  ──▶ FastAPI ──▶ MySQL
```

---

## Quick start

```bash
cp .env.example .env          # then change the passwords
docker compose up --build

# once the stack is healthy, load demo data
docker compose exec backend python -m app.seed
```

Open **http://localhost:8080**

> **Before the first build:** the frontend Dockerfile uses `npm ci`, which
> requires a committed `package-lock.json`. If you do not have one yet, run
> `cd frontend && npm install` once and commit the lockfile. This is
> deliberate — `npm ci` installs exactly what the lockfile pins, so a build
> six months from now produces the same bundle as one today.

### Running without Docker

```bash
# Backend
cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000

# Frontend, separate terminal
cd frontend
npm install
npm run dev                   # http://localhost:5173
```

Create the database first:

```sql
CREATE DATABASE pulsedesk CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
```

Vite proxies `/api` to port 8000, so the browser talks to a single origin in
development exactly as it does in production.

### Tests

```bash
cd backend
pip install -r requirements-dev.txt
pytest -v
```

---

## API

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/healthz` | Liveness. Does not touch the database. |
| `GET` | `/readyz` | Readiness. Checks the database; 503 when unreachable. |
| `GET` | `/metrics` | Prometheus exposition. |
| `GET` | `/api/incidents` | List, filterable by `status` and `service`. |
| `POST` | `/api/incidents` | Declare an incident. |
| `GET` | `/api/incidents/stats` | Aggregates for the console header. |
| `GET` | `/api/incidents/{id}` | Fetch one. |
| `PATCH` | `/api/incidents/{id}` | Update; moving to `resolved` stamps the clock. |
| `DELETE` | `/api/incidents/{id}` | Remove. |

Interactive docs at `/docs`, disabled automatically when
`ENVIRONMENT=production`.

---

## Interface

The console is designed as an instrument panel rather than a business
dashboard. Its single job is to answer *how bad is it right now, and how long
has it been burning?*

- **The header trace is live and data-driven.** Its amplitude, rate and colour
  come from the worst currently-open severity — a flat green resting rhythm
  when nothing is open, fast coral spikes when a SEV1 is active. The same value
  drives the status word and the beacon.
- **Severity supplies the only saturated colour on the page.** Everything else
  is a cool neutral, so any colour on screen carries information rather than
  decorating.
- **Open incidents are shown as a proportional ladder,** not four equal cards.
  Severity is an ordered scale, and equal cards would imply the levels are
  peers.
- **The running clock is the largest type on each row,** because elapsed time is
  the number people actually watch during an incident.

Typography: Chakra Petch (display, drawn from instrument lettering), Archivo
(body), JetBrains Mono (every figure and timer, tabular so digits do not shift
as they tick).

---

## Decisions and trade-offs

**Liveness and readiness check different things.** `/healthz` deliberately does
not check MySQL. Liveness answers "is this process wedged?" — if it also checked
the database, one brief blip would restart every healthy instance at once and
turn a minor problem into a full outage. `/readyz` does check it, because an
instance that cannot reach MySQL should leave the load balancer without being
killed; it can recover on its own.

**MySQL needs both `pool_pre_ping` and `pool_recycle`.** MySQL closes idle
connections after `wait_timeout` — 8 hours by default, often far lower on
managed instances. A pooled connection the server already dropped produces the
classic *"MySQL server has gone away"*. `pool_recycle` retires connections
before that timeout arrives; `pool_pre_ping` catches unexpected drops. Two
different failure modes, both need covering.

**All timestamps are UTC, stored naive, re-labelled on output.** MySQL's
`DATETIME` carries no timezone, so writing an aware datetime silently discards
the offset and a server in a non-UTC timezone corrupts every record. The
serialiser reattaches the UTC offset on the way out — without that step,
JavaScript reads timestamps as *local* time and every live counter runs an hour
wrong through British Summer Time. There is a test asserting the `+00:00`
suffix.

**The database password is URL-encoded into the connection string.** MySQL
passwords commonly contain `@`, `#` or `:`, all of which have meaning inside a
URI and would otherwise truncate it silently.

**MySQL healthcheck uses `mysqladmin ping`, not a TCP check.** MySQL accepts
connections for several seconds before it can serve queries, and the backend
crashes if its first query lands in that window. Compose waits on
`service_healthy`, not `service_started`.

**Metrics use the route template, not the request path.** Recording
`/api/incidents/{incident_id}` rather than the resolved URL keeps cardinality
bounded. Labelling by raw path would create a time series per incident ID —
the standard way to exhaust a Prometheus server.

**The open-incident gauge is rebuilt at startup.** Counters survive restarts
because Prometheus handles resets; a Gauge starts at zero in a fresh process.
Without `sync_open_gauge()` every deployment would silently corrupt the count
until the next resolve.

**Histogram buckets are chosen, not defaulted.** Latency buckets sit around the
250 ms target; resolution-time buckets run from one minute to one day. Default
buckets would put every observation in the same bucket and make the percentiles
meaningless.

**MTTR is computed in Python, not SQL.** MySQL's `TIMESTAMPDIFF` would be
faster, but its syntax differs from SQLite's, and the tests run on SQLite.
Exercising a different code path in tests than in production is worse than the
lost milliseconds. Past roughly 100k resolved rows this belongs in a view.

**Status changes update optimistically.** The row responds immediately and the
background refresh reconciles with the server. On a slow connection the
alternative is a UI that feels broken during an outage — the worst possible
moment for it.

**One clock timer for the whole tree.** Every running counter is driven by a
single interval in `App`. Per-row timers drift out of step and visibly disagree.

**The frontend has no runtime JavaScript server.** Vite compiles to static
files, so the runtime image is nginx plus the bundle. `node_modules` — tens of
thousands of files and the source of nearly every frontend CVE — never leaves
the build stage.

**The bundle never learns a backend hostname.** nginx proxies `/api` on the
same origin, and the backend address arrives at container start via `envsubst`.
One image is promoted from development to production unchanged, and CORS never
enters the picture.

**Schemas are separate from ORM models.** The database schema and the public API
contract change for different reasons and at different rates. Coupling them
turns every column rename into a breaking API change.

---

## Container hardening

- Multi-stage builds: compilers and `node_modules` stay in the builder stage.
- Non-root with explicit UIDs (10001 backend, 101 frontend). Kubernetes
  `runAsNonRoot` only verifies the UID is not 0, so pinning it means image and
  manifest agree.
- Base images patched during build; package caches removed.
- `no-new-privileges` on every Compose service.
- MySQL is not published to the host — nothing outside the network needs it.
- Secrets come from the environment only; `.env` is gitignored.
- nginx sets `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`,
  `Permissions-Policy` and a strict CSP. Because the app loads no third-party
  JavaScript, `script-src 'self'` is the complete set — injected content has
  nowhere to call home.
- No `HEALTHCHECK` instruction: Kubernetes probes supersede it, and two systems
  disagreeing about container health is worse than one.

---

## Known gaps

Stated plainly rather than left to be discovered.

- **No authentication.** Anyone who can reach the service can declare and delete
  incidents. Fine for a demonstration, not for anything real.
- **Schema created with `create_all()`.** Real deployments need Alembic
  migrations run as a separate step so changes are versioned and reversible.
- **Reference generation is not concurrency-safe.** Two simultaneous writes can
  read the same maximum and collide on the unique constraint. A MySQL
  `AUTO_INCREMENT` column is the correct fix.
- **No rate limiting** on write endpoints.
- **No pagination metadata** — `limit`/`offset` are accepted but no total count
  is returned.
- **Tests run against SQLite,** so connection pooling, `ENUM` storage and
  `DATETIME` precision are not covered. A smoke test against real MySQL after
  deployment closes that gap.
- **Fonts load from Google Fonts.** Self-host them for an air-gapped
  deployment, or the type falls back to system sans.

---

## Roadmap

1. Kubernetes manifests and a Helm chart — probes, resource limits,
   `securityContext`, HPA, PodDisruptionBudget.
2. Terraform: VPC, EKS, RDS for MySQL, ECR — modules, remote state in S3 with
   DynamoDB locking, separate dev and prod.
3. CI/CD in GitHub Actions with security gates: Semgrep (SAST), pip-audit and
   `npm audit` (dependencies), Trivy (image), Checkov (IaC), gitleaks (secrets).
   Fail on critical findings.
4. Supply chain: SBOM with syft, image signing with cosign (keyless, OIDC).
5. GitOps: ArgoCD, automated sync, `git revert` as the rollback mechanism.
6. Policy: Kyverno admission control — non-root enforced, resource limits
   required, signed images only.
7. Secrets: External Secrets Operator backed by AWS Secrets Manager.
8. Observability: Prometheus, Grafana, Loki; SLO-based alerts with a written
   runbook per alert.

---

## Project layout

```
pulsedesk/
├── docker-compose.yml
├── .env.example
├── backend/
│   ├── Dockerfile
│   ├── requirements.txt
│   ├── app/
│   │   ├── config.py       # all settings from environment variables
│   │   ├── database.py     # engine, pooling, session lifecycle
│   │   ├── models.py       # ORM models, UTC handling
│   │   ├── schemas.py      # API contract, timestamp serialisation
│   │   ├── crud.py         # queries and metric side effects
│   │   ├── metrics.py      # RED + business metrics
│   │   ├── main.py         # routes, probes, structured logging
│   │   └── seed.py         # demo data
│   └── tests/test_api.py
└── frontend/
    ├── Dockerfile
    ├── nginx.conf
    ├── package.json
    └── src/
        ├── App.jsx
        ├── api.js          # HTTP client, error normalisation
        ├── format.js       # duration and clock formatting
        ├── styles.css      # design tokens and all styling
        ├── components/     # CommandBar, PulseWave, SeverityLadder,
        │                   # Ledger, IncidentRow, DeclareForm
        └── hooks/          # useIncidents, useLiveClock, useBuildInfo
```
