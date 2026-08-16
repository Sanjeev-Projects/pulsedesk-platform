import { useEffect, useState } from "react";

import { api } from "../api.js";

/**
 * Fetch build metadata from /healthz.
 *
 * Displaying the environment and commit SHA in the header means anyone
 * looking at the console can tell which build they are actually seeing —
 * useful during a deploy, and the first thing to check when a fix appears not
 * to have taken effect.
 */
export function useBuildInfo() {
  const [info, setInfo] = useState(null);

  useEffect(() => {
    let cancelled = false;

    api
      .getBuildInfo()
      .then((data) => {
        if (!cancelled) setInfo(data);
      })
      .catch(() => {
        if (!cancelled) setInfo({ environment: "unreachable", version: "—" });
      });

    // Guard against setting state after unmount, which React warns about in
    // development and which leaks in tests.
    return () => {
      cancelled = true;
    };
  }, []);

  return info;
}
