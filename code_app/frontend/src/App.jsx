import { useMemo } from "react";

import CommandBar from "./components/CommandBar.jsx";
import DeclareForm from "./components/DeclareForm.jsx";
import Ledger from "./components/Ledger.jsx";
import SeverityLadder from "./components/SeverityLadder.jsx";
import { useIncidents } from "./hooks/useIncidents.js";
import { useLiveClock } from "./hooks/useLiveClock.js";

const SEVERITY_ORDER = ["SEV1", "SEV2", "SEV3", "SEV4"];

export default function App() {
  const {
    incidents,
    stats,
    filter,
    setFilter,
    error,
    loading,
    declare,
    setStatus,
    remove,
  } = useIncidents();

  // One timer at the top of the tree drives every running clock in step.
  // Per-row timers drift apart and visibly disagree with each other.
  useLiveClock(1000);

  // The worst currently-open severity. This single value drives the ECG trace,
  // the beacon colour and the status word — so the whole header responds to
  // real state rather than being decorative.
  const worstSeverity = useMemo(() => {
    const counts = stats?.by_severity ?? {};
    return SEVERITY_ORDER.find((level) => (counts[level] ?? 0) > 0) || "CALM";
  }, [stats]);

  const knownServices = useMemo(
    () => [...new Set(incidents.map((incident) => incident.service))].sort(),
    [incidents]
  );

  return (
    <div className="console">
      <CommandBar stats={stats} worstSeverity={worstSeverity} />

      <main className="grid">
        <aside className="grid__side">
          <SeverityLadder stats={stats} />
          <DeclareForm onDeclare={declare} knownServices={knownServices} />
        </aside>

        <Ledger
          incidents={incidents}
          filter={filter}
          onFilterChange={setFilter}
          onSetStatus={setStatus}
          onDelete={remove}
          loading={loading}
          error={error}
        />
      </main>
    </div>
  );
}
