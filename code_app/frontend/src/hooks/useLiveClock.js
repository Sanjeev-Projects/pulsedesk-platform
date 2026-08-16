import { useEffect, useState } from "react";

/**
 * Re-render on a fixed interval so live elapsed-time counters tick.
 *
 * A single timer at the top of the tree drives every open incident's clock.
 * Giving each row its own interval would mean dozens of timers firing out of
 * step, and the numbers would visibly disagree with each other.
 */
export function useLiveClock(intervalMs = 1000) {
  const [tick, setTick] = useState(0);

  useEffect(() => {
    const timer = setInterval(() => setTick((value) => value + 1), intervalMs);
    return () => clearInterval(timer);
  }, [intervalMs]);

  return tick;
}
