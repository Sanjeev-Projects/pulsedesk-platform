import { useEffect, useRef } from "react";

/**
 * Live ECG trace, driven by real incident state.
 *
 * This is the signature element. The rate and amplitude come from the worst
 * currently-open severity, so the waveform is an instrument rather than
 * decoration: a flat calm line means nothing is open, sharp fast spikes mean
 * a SEV1 is burning. Someone glancing at a wall display reads the situation
 * before reading a single number.
 *
 * Canvas rather than an animated SVG path, because the trace scrolls
 * continuously — redrawing a path string 60 times a second thrashes the DOM,
 * while a canvas is a single blit.
 */

// Amplitude, beat spacing and speed per severity. Ordered worst to calmest.
const PROFILES = {
  SEV1: { amplitude: 0.92, interval: 26, speed: 2.6, color: "--sev1" },
  SEV2: { amplitude: 0.66, interval: 40, speed: 1.9, color: "--sev2" },
  SEV3: { amplitude: 0.42, interval: 58, speed: 1.4, color: "--sev3" },
  SEV4: { amplitude: 0.26, interval: 78, speed: 1.1, color: "--sev4" },
  CALM: { amplitude: 0.14, interval: 104, speed: 0.9, color: "--vital" },
};

/** Single QRS-complex shape, sampled at position x within one beat. */
function beatShape(position, interval) {
  const t = position / interval;

  // Flat baseline for most of the cycle, then P wave, spike, T wave.
  if (t < 0.42) return 0;
  if (t < 0.5) return Math.sin((t - 0.42) / 0.08 * Math.PI) * 0.16; // P
  if (t < 0.55) return -((t - 0.5) / 0.05) * 0.22; //                  Q dip
  if (t < 0.6) return ((t - 0.55) / 0.05) * 1.0 - 0.22; //             R rise
  if (t < 0.66) return 1.0 - ((t - 0.6) / 0.06) * 1.4; //              S fall
  if (t < 0.72) return -0.4 + ((t - 0.66) / 0.06) * 0.4; //            recover
  if (t < 0.88) return Math.sin((t - 0.72) / 0.16 * Math.PI) * 0.24; // T
  return 0;
}

export default function PulseWave({ worstSeverity }) {
  const canvasRef = useRef(null);
  // Held in a ref so the animation loop reads the latest value without being
  // torn down and restarted on every state change.
  const severityRef = useRef(worstSeverity);
  severityRef.current = worstSeverity;

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;

    const ctx = canvas.getContext("2d");
    const styles = getComputedStyle(document.documentElement);
    const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)")
      .matches;

    let frame;
    let offset = 0;
    let width = 0;
    let height = 0;

    // Match the backing store to the device pixel ratio, or the trace looks
    // soft on retina displays.
    function resize() {
      const ratio = window.devicePixelRatio || 1;
      const rect = canvas.getBoundingClientRect();
      width = rect.width;
      height = rect.height;
      canvas.width = width * ratio;
      canvas.height = height * ratio;
      ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
    }

    function draw() {
      const profile = PROFILES[severityRef.current] || PROFILES.CALM;
      const stroke = styles.getPropertyValue(profile.color).trim() || "#3DDC97";
      const mid = height / 2;
      const scale = (height / 2) * profile.amplitude;

      ctx.clearRect(0, 0, width, height);

      // Baseline
      ctx.strokeStyle = styles.getPropertyValue("--rule").trim() || "#1E3540";
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(0, mid);
      ctx.lineTo(width, mid);
      ctx.stroke();

      // Trace
      ctx.strokeStyle = stroke;
      ctx.lineWidth = 1.75;
      ctx.lineJoin = "round";
      ctx.lineCap = "round";
      ctx.beginPath();

      for (let x = 0; x <= width; x += 1) {
        const position = (x + offset) % profile.interval;
        const y = mid - beatShape(position, profile.interval) * scale;
        if (x === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      }
      ctx.stroke();

      // A single leading dot marks the live edge. Only for SEV1 and SEV2 —
      // the calmer states do not need attention drawn to them.
      if (severityRef.current === "SEV1" || severityRef.current === "SEV2") {
        const position = (width + offset) % profile.interval;
        const y = mid - beatShape(position, profile.interval) * scale;
        ctx.fillStyle = stroke;
        ctx.beginPath();
        ctx.arc(width - 1, y, 2.5, 0, Math.PI * 2);
        ctx.fill();
      }

      if (!reduceMotion) {
        offset += profile.speed;
        frame = requestAnimationFrame(draw);
      }
    }

    resize();
    draw();

    window.addEventListener("resize", resize);
    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("resize", resize);
    };
  }, []);

  return (
    <canvas
      ref={canvasRef}
      className="pulsewave"
      role="img"
      aria-label={
        worstSeverity === "CALM"
          ? "Vital sign trace: all services steady"
          : `Vital sign trace: highest open severity ${worstSeverity}`
      }
    />
  );
}
