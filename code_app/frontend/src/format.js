/** Formatting helpers shared across components. */

/**
 * Duration in the largest two units. "2h 14m", never "2 hours 14 minutes
 * 33 seconds".
 */
export function formatDuration(seconds) {
  if (seconds === null || seconds === undefined) return "--";

  const total = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;

  if (hours > 0) return `${hours}h ${String(minutes).padStart(2, "0")}m`;
  if (minutes > 0) return `${minutes}m ${String(secs).padStart(2, "0")}s`;
  return `${secs}s`;
}

/**
 * Stopwatch format, HH:MM:SS, zero-padded so the digits never shift position
 * as the number changes. Used for the running clock on each incident, where a
 * jittering width would be distracting.
 */
export function formatClock(seconds) {
  if (seconds === null || seconds === undefined) return "--:--:--";

  const total = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;

  return [hours, minutes, secs].map((n) => String(n).padStart(2, "0")).join(":");
}

/**
 * Seconds elapsed since an ISO timestamp.
 *
 * The API sends an explicit UTC offset, so this parses correctly in any
 * timezone. Without that offset the browser would read the timestamp as local
 * time and return a negative value east of UTC.
 */
export function secondsSince(isoTimestamp) {
  return (Date.now() - new Date(isoTimestamp).getTime()) / 1000;
}
