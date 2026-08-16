import { useCallback, useEffect, useRef, useState } from "react";

import { api } from "../api.js";

/**
 * Owns all incident data: fetching, filtering, polling and mutations.
 *
 * Keeping this in a hook rather than in App means the components stay
 * presentational and the data logic can be reasoned about (and later tested)
 * on its own.
 */
export function useIncidents(pollIntervalMs = 15000) {
  const [incidents, setIncidents] = useState([]);
  const [stats, setStats] = useState(null);
  const [filter, setFilter] = useState("");
  const [error, setError] = useState(null);
  const [loading, setLoading] = useState(true);

  // Read the current filter inside the polling interval without making the
  // interval a dependency — otherwise every filter change would tear down and
  // recreate the timer.
  const filterRef = useRef(filter);
  filterRef.current = filter;

  const load = useCallback(async ({ quiet = false } = {}) => {
    if (!quiet) setLoading(true);
    try {
      const [nextIncidents, nextStats] = await Promise.all([
        api.listIncidents(filterRef.current),
        api.getStats(),
      ]);
      setIncidents(nextIncidents);
      setStats(nextStats);
      setError(null);
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }, []);

  // Reload whenever the filter changes.
  useEffect(() => {
    load();
  }, [filter, load]);

  // Background refresh, so incidents declared by someone else appear without
  // a manual reload. Quiet, so it never flashes the loading state.
  useEffect(() => {
    const timer = setInterval(() => load({ quiet: true }), pollIntervalMs);
    return () => clearInterval(timer);
  }, [load, pollIntervalMs]);

  const declare = useCallback(
    async (payload) => {
      await api.declareIncident(payload);
      await load({ quiet: true });
    },
    [load]
  );

  const setStatus = useCallback(
    async (id, status) => {
      // Optimistic update: the row responds immediately and the refresh that
      // follows reconciles it with the server. On a slow connection the
      // alternative is a UI that feels broken during an outage, which is
      // exactly the wrong moment for it.
      setIncidents((current) =>
        current.map((incident) =>
          incident.id === id ? { ...incident, status } : incident
        )
      );
      try {
        await api.updateIncident(id, { status });
      } finally {
        await load({ quiet: true });
      }
    },
    [load]
  );

  const remove = useCallback(
    async (id) => {
      setIncidents((current) => current.filter((incident) => incident.id !== id));
      try {
        await api.deleteIncident(id);
      } finally {
        await load({ quiet: true });
      }
    },
    [load]
  );

  return {
    incidents,
    stats,
    filter,
    setFilter,
    error,
    loading,
    declare,
    setStatus,
    remove,
    reload: load,
  };
}
