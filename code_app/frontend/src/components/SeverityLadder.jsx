/**
 * Open incidents by severity, as proportional bars.
 *
 * A ladder rather than four identical stat cards or a pie chart: severity is
 * an ordered scale, so the vertical stack encodes that order, and bar length
 * encodes proportion. Four equal cards would imply the levels are peers,
 * which they are not.
 */

const LEVELS = [
  { key: "SEV1", label: "Total outage" },
  { key: "SEV2", label: "Major degradation" },
  { key: "SEV3", label: "Partial impact" },
  { key: "SEV4", label: "Minor" },
];

export default function SeverityLadder({ stats }) {
  const counts = stats?.by_severity ?? {};
  // Scale bars against the busiest level so the shape stays readable whether
  // the worst count is 2 or 40. Floor of 1 avoids dividing by zero.
  const peak = Math.max(1, ...LEVELS.map(({ key }) => counts[key] ?? 0));

  return (
    <section className="ladder" aria-label="Open incidents by severity">
      <h2 className="panel__title">Open by severity</h2>

      {LEVELS.map(({ key, label }) => {
        const count = counts[key] ?? 0;
        return (
          <div className="rung" key={key} data-sev={key} data-empty={count === 0}>
            <span className="rung__code">{key}</span>
            <div className="rung__track">
              <div
                className="rung__bar"
                style={{ width: `${(count / peak) * 100}%` }}
              />
            </div>
            <span className="rung__count">{count}</span>
            <span className="rung__label">{label}</span>
          </div>
        );
      })}
    </section>
  );
}
