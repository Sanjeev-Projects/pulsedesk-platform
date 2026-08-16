/**
 * API client.
 *
 * All requests are same-origin: Vite proxies /api in development and nginx
 * proxies it in production. Nothing here knows the backend's hostname, so the
 * built bundle is environment-independent and can be promoted from staging to
 * production without a rebuild.
 */

const BASE = "/api";

/** Thrown for any non-2xx response, carrying a message safe to display. */
export class ApiError extends Error {
  constructor(message, status) {
    super(message);
    this.name = "ApiError";
    this.status = status;
  }
}

async function request(path, options = {}) {
  let response;
  try {
    response = await fetch(`${BASE}${path}`, {
      headers: { "Content-Type": "application/json" },
      ...options,
    });
  } catch {
    // fetch only rejects on network failure, never on HTTP status codes.
    throw new ApiError("Cannot reach the API.", 0);
  }

  if (!response.ok) {
    throw new ApiError(await readError(response), response.status);
  }

  return response.status === 204 ? null : response.json();
}

/** Turn a FastAPI error body into one readable sentence. */
async function readError(response) {
  try {
    const body = await response.json();
    if (Array.isArray(body.detail)) {
      // 422 validation errors arrive as a list of field-level objects.
      return body.detail.map((item) => item.msg).join(". ");
    }
    if (body.detail) return body.detail;
  } catch {
    /* no JSON body; fall through to the status-code message */
  }
  return `Request failed (${response.status}).`;
}

export const api = {
  listIncidents(status) {
    const query = status ? `?status=${encodeURIComponent(status)}` : "";
    return request(`/incidents${query}`);
  },

  getStats() {
    return request("/incidents/stats");
  },

  declareIncident(payload) {
    return request("/incidents", {
      method: "POST",
      body: JSON.stringify(payload),
    });
  },

  updateIncident(id, changes) {
    return request(`/incidents/${id}`, {
      method: "PATCH",
      body: JSON.stringify(changes),
    });
  },

  deleteIncident(id) {
    return request(`/incidents/${id}`, { method: "DELETE" });
  },

  /** Build metadata. /healthz sits outside /api, so it is fetched directly. */
  async getBuildInfo() {
    const response = await fetch("/healthz");
    if (!response.ok) throw new ApiError("Health check failed", response.status);
    return response.json();
  },
};
