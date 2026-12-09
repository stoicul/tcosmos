import React, { useEffect, useRef } from "react";
import type { AmbientEffect } from "../../bridge/types";
import { terminalRegistry } from "./terminalRegistry";

interface Props {
  paneId: string;
  effect: AmbientEffect;
  intensity: number;
  isCommandRunning?: boolean;
}

interface FlakeSpec {
  baseX: number;
  baseY: number;
  radius: number;
  speedY: number;
  swayAmp: number;
  swayFreq: number;
  phase: number;
  baseAlpha: number;
}

const FLAKES: FlakeSpec[] = Array.from({ length: 72 }, (_, i) => {
  const s1 = ((i * 73 + 19) % 997) / 997;
  const s2 = ((i * 193 + 41) % 991) / 991;
  const s3 = ((i * 313 + 7) % 983) / 983;
  const s4 = ((i * 439 + 53) % 977) / 977;
  const depth = 0.35 + 0.65 * s3;
  return {
    baseX: s1,
    baseY: s2,
    radius: 1.0 + 1.8 * depth,
    speedY: 16 + 34 * depth,
    swayAmp: 6 + 14 * s4,
    swayFreq: 0.45 + 0.75 * s3,
    phase: s4 * Math.PI * 2,
    baseAlpha: 0.16 + 0.36 * depth,
  };
});

export function stepSnowAccumulation(
  current: number,
  activityLevel: number,
  isCommandRunning: boolean,
  dt: number,
): number {
  const clampedDt = Math.min(0.25, Math.max(0, dt));
  const drive = Math.min(1, Math.max(activityLevel, isCommandRunning ? 0.35 : 0));
  if (drive > 0.03) {
    // Active typing, output bursts, or running commands melt the accumulated snowdrift.
    const meltRate = 0.14 + 0.45 * drive;
    return Math.max(0, current - clampedDt * meltRate);
  }
  const idleGrowthRate = 0.055;
  return Math.min(1, current + clampedDt * idleGrowthRate);
}

export const AmbientEffectOverlay: React.FC<Props> = ({
  paneId,
  effect,
  intensity,
  isCommandRunning = false,
}) => {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const runningRef = useRef(isCommandRunning);
  const accumRef = useRef(0);

  useEffect(() => {
    runningRef.current = isCommandRunning;
  }, [isCommandRunning]);

  useEffect(() => {
    if (effect === "none") return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    const clampedIntensity = Math.min(1, Math.max(0.15, intensity));
    const activeCount = Math.max(14, Math.min(FLAKES.length, Math.round(FLAKES.length * clampedIntensity)));
    const alphaScale = 0.55 + 0.45 * clampedIntensity;
    const reducedMotion =
      typeof window !== "undefined" &&
      window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;

    let width = 0;
    let height = 0;
    const syncSize = () => {
      const parent = canvas.parentElement;
      if (!parent) return;
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      width = parent.clientWidth;
      height = parent.clientHeight;
      canvas.width = Math.max(1, Math.floor(width * dpr));
      canvas.height = Math.max(1, Math.floor(height * dpr));
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    };

    syncSize();
    const observer = new ResizeObserver(syncSize);
    if (canvas.parentElement) observer.observe(canvas.parentElement);

    let rafId = 0;
    let lastDraw = 0;
    const startMs = performance.now();

    const drawFrame = (nowMs: number) => {
      if (nowMs - lastDraw >= 32) {
        const dt = lastDraw > 0 ? (nowMs - lastDraw) / 1000 : 0.033;
        lastDraw = nowMs;
        const t = reducedMotion ? 0 : (nowMs - startMs) / 1000;
        const act = terminalRegistry.getActivityLevel(paneId);
        accumRef.current = stepSnowAccumulation(accumRef.current, act, runningRef.current, dt);

        ctx.clearRect(0, 0, width, height);

        if (width > 8 && height > 8) {
          const spanH = height + 12;
          for (let i = 0; i < activeCount; i++) {
            const f = FLAKES[i];
            const y = ((f.baseY * spanH + t * f.speedY) % spanH) - 6;
            const sway = Math.sin(t * f.swayFreq + f.phase) * f.swayAmp;
            let x = (f.baseX * width + sway) % width;
            if (x < 0) x += width;

            ctx.beginPath();
            ctx.arc(x, y, f.radius, 0, Math.PI * 2);
            ctx.fillStyle = `rgba(255, 255, 255, ${(f.baseAlpha * alphaScale).toFixed(3)})`;
            ctx.fill();
          }

          const accum = accumRef.current;
          if (accum > 0.01) {
            const maxDriftH = (8 + 10 * clampedIntensity) * accum;
            const stepX = Math.max(8, width / 42);

            // Back soft ridge
            ctx.beginPath();
            ctx.moveTo(0, height);
            for (let px = 0; px <= width + stepX; px += stepX) {
              const cx = Math.min(width, px);
              const wave =
                0.65 + 0.22 * Math.sin(cx * 0.017 + 0.6) + 0.13 * Math.cos(cx * 0.043 + 1.4);
              ctx.lineTo(cx, height - maxDriftH * 1.15 * wave);
            }
            ctx.lineTo(width, height);
            ctx.closePath();
            ctx.fillStyle = `rgba(255, 255, 255, ${(0.14 * alphaScale * Math.min(1, accum * 1.4)).toFixed(3)})`;
            ctx.fill();

            // Front snowbank with soft vertical gradient
            ctx.beginPath();
            ctx.moveTo(0, height);
            for (let px = 0; px <= width + stepX; px += stepX) {
              const cx = Math.min(width, px);
              const wave =
                0.6 + 0.24 * Math.sin(cx * 0.023 + 2.1) + 0.16 * Math.cos(cx * 0.051 + 0.3);
              ctx.lineTo(cx, height - maxDriftH * wave);
            }
            ctx.lineTo(width, height);
            ctx.closePath();
            const grad = ctx.createLinearGradient(0, height - maxDriftH, 0, height);
            grad.addColorStop(0, `rgba(255, 255, 255, ${(0.34 * alphaScale).toFixed(3)})`);
            grad.addColorStop(1, `rgba(255, 255, 255, ${(0.15 * alphaScale).toFixed(3)})`);
            ctx.fillStyle = grad;
            ctx.fill();
          }
        }
      }
      if (!reducedMotion) {
        rafId = window.requestAnimationFrame(drawFrame);
      }
    };

    rafId = window.requestAnimationFrame(drawFrame);

    return () => {
      if (rafId) window.cancelAnimationFrame(rafId);
      observer.disconnect();
    };
  }, [paneId, effect, intensity]);

  if (effect === "none") return null;

  return <canvas ref={canvasRef} className="ambient-effect-canvas" aria-hidden="true" />;
};
