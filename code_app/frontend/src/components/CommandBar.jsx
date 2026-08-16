import PulseWave from "./PulseWave.jsx";
import { formatDuration } from "../format.js";
import { useBuildInfo } from "../hooks/useBuildInfo.js";

/**
 * Masthead and primary readout.
 *
 * The status word ("CRITICAL", "DEGRADED", "STEADY") is derived from the worst
 * open severity rather than from a count, because that is the judgement an
 * on-call engineer makes first. Counts follow it as supporting detail.
 */

const STATUS = {
  SEV1: { word: "Critical", tone: "sev1" },
  SEV2: { word: "Degraded", tone: "sev2" },
  SEV3: { word: "Impaired", tone: "sev3" },
  SEV4: { word: "Minor", tone: "sev4" },
  CALM: { word: "Steady", tone: "vital" },
};

export default function CommandBar({ stats, worstSeverity }) {
  const build = useBuildInfo();
  const status = STATUS[worstSeverity] || STATUS.CALM;

  return (
    <header className="command">
      <div className="command__brand">
        <span className={`beacon beacon--${status.tone}`} aria-hidden="true" />
        <div>
          <h1>PulseDesk</h1>
          <p className="command__eyebrow">Incident command</p>
        </div>
      </div>

      <div className="command__wave">
        <PulseWave worstSeverity={worstSeverity} />
      </div>

      <div className="command__readout">
        <p className={`readout__status readout__status--${status.tone}`}>
          {status.word}
        </p>
        <dl className="readout__figures">
          <div>
            <dt>Active</dt>
            <dd>{stats?.open ?? "--"}</dd>
          </div>
          <div>
            <dt>Closed</dt>
            <dd>{stats?.resolved ?? "--"}</dd>
          </div>
          <div>
            <dt>Median fix</dt>
            <dd>
              {stats?.mttr_seconds == null
                ? "--"
                : formatDuration(stats.mttr_seconds)}
            </dd>
          </div>
        </dl>
        <p className="command__build">
          {build?.environment ?? "--"} · {build?.version ?? "--"}
        </p>
      </div>
    </header>
  );
}
