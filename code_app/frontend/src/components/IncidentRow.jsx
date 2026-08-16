import { formatClock, secondsSince } from "../format.js";

const NEXT = [
  { value: "investigating", label: "Investigating" },
  { value: "monitoring", label: "Monitoring" },
];

/**
 * One incident as an instrument strip.
 *
 * Modelled on an air-traffic control strip: a severity-coloured edge, a
 * monospace reference, and a running clock. The clock is the element people
 * actually watch during an outage, so it gets the largest type on the row.
 */
export default function IncidentRow({ incident, onSetStatus, onDelete }) {
  const isResolved = incident.status === "resolved";
  const elapsed = isResolved
    ? incident.duration_seconds
    : secondsSince(incident.created_at);

  return (
    <article
      className="strip"
      data-sev={incident.severity}
      data-status={incident.status}
    >
      <div className="strip__edge" aria-hidden="true" />

      <div className="strip__clock">
        <span className="strip__time">{formatClock(elapsed)}</span>
        <span className="strip__timelabel">
          {isResolved ? "to resolve" : "elapsed"}
        </span>
      </div>

      <div className="strip__body">
        <div className="strip__meta">
          <span className="strip__ref">{incident.reference}</span>
          <span className="strip__sev">{incident.severity}</span>
          <span className="strip__service">{incident.service}</span>
          <span className="strip__state">{incident.status}</span>
        </div>
        <h3 className="strip__title">{incident.title}</h3>
        {incident.description && (
          <p className="strip__note">{incident.description}</p>
        )}
      </div>

      <div className="strip__actions">
        {!isResolved &&
          NEXT.filter(({ value }) => value !== incident.status).map(
            ({ value, label }) => (
              <button
                className="act"
                key={value}
                onClick={() => onSetStatus(incident.id, value)}
              >
                {label}
              </button>
            )
          )}
        {!isResolved && (
          <button
            className="act act--resolve"
            onClick={() => onSetStatus(incident.id, "resolved")}
          >
            Resolve
          </button>
        )}
        <button
          className="act act--remove"
          onClick={() => onDelete(incident.id)}
          aria-label={`Delete ${incident.reference}`}
        >
          Delete
        </button>
      </div>
    </article>
  );
}
