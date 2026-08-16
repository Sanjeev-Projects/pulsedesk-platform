import IncidentRow from "./IncidentRow.jsx";

const FILTERS = [
  { value: "", label: "All" },
  { value: "open", label: "Open" },
  { value: "investigating", label: "Investigating" },
  { value: "monitoring", label: "Monitoring" },
  { value: "resolved", label: "Resolved" },
];

export default function Ledger({
  incidents,
  filter,
  onFilterChange,
  onSetStatus,
  onDelete,
  loading,
  error,
}) {
  return (
    <section className="ledger">
      <div className="ledger__bar">
        <h2 className="panel__title">Incident log</h2>
        <div className="tabs" role="group" aria-label="Filter incidents">
          {FILTERS.map(({ value, label }) => (
            <button
              className={`tab${filter === value ? " is-on" : ""}`}
              key={label}
              onClick={() => onFilterChange(value)}
              aria-pressed={filter === value}
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      <div aria-live="polite">
        {error ? (
          <div className="state state--error">
            <p>The API is not responding.</p>
            <span>{error} Check the backend is running, then reload.</span>
          </div>
        ) : loading ? (
          <div className="state">
            <p>Reading the log</p>
          </div>
        ) : incidents.length === 0 ? (
          <div className="state">
            <p>{filter ? "No incidents at this stage." : "All services steady."}</p>
            <span>
              {filter
                ? "Try a different filter."
                : "Declare an incident when something breaks."}
            </span>
          </div>
        ) : (
          incidents.map((incident) => (
            <IncidentRow
              incident={incident}
              key={incident.id}
              onSetStatus={onSetStatus}
              onDelete={onDelete}
            />
          ))
        )}
      </div>
    </section>
  );
}
