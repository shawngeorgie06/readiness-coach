import type { Driver, PillarScore, RecoveryInput } from "./types.js";

function clamp(n: number, min = 0, max = 100): number {
  return Math.max(min, Math.min(max, n));
}

/** Fraction above or below normal, or null when today's reading or the baseline is missing. */
export function deltaFromBaseline(today: number | null, baseline: number | null): number | null {
  return today == null || baseline == null ? null : (today - baseline) / Math.max(baseline, 1);
}

export function scoreRecovery(input: RecoveryInput): PillarScore {
  // A missing reading scores the same as a normal day: it is not evidence either way. computeReadiness caps the decision.
  const hrvDelta = deltaFromBaseline(input.hrvMs, input.hrvBaseline30dMs);
  // +20% HRV → ~100, -20% → ~0 on this component
  const hrvScore = clamp(50 + (hrvDelta ?? 0) * 250);

  const rhrDelta = deltaFromBaseline(input.restingHrBpm, input.restingHrBaseline30dBpm);
  // Elevated RHR hurts.
  const rhrScore = clamp(50 - (rhrDelta ?? 0) * 400);

  // Unknown optional data should not reduce an otherwise favorable recovery score.
  let overnightScore = 100;
  if (input.overnightHrBpm != null) {
    const overnightDelta =
      (input.overnightHrBpm - input.restingHrBaseline30dBpm) /
      Math.max(input.restingHrBaseline30dBpm, 1);
    overnightScore = clamp(60 - overnightDelta * 300);
  }

  const raw = hrvScore * 0.55 + rhrScore * 0.3 + overnightScore * 0.15;
  const drivers: Driver[] = [];
  if (input.hrvMs == null) {
    drivers.push({
      text: "No HRV reading for this day",
      detail: "No heart-rate variability was recorded for this day, so it neither raised nor lowered the score.",
    });
  } else if (input.hrvBaseline30dMs == null || hrvDelta == null) {
    drivers.push({
      text: `HRV ${input.hrvMs.toFixed(0)}ms · no average yet`,
      detail: `Heart-rate variability is ${input.hrvMs.toFixed(0)}ms. There are no earlier readings to compare it with, so it neither raised nor lowered the score.`,
    });
  } else {
    const hrvPct = hrvDelta * 100;
    const hrvQualifier =
      hrvDelta >= 0.05 ? "above your normal" : hrvDelta <= -0.05 ? "below your normal" : "normal for you";
    drivers.push({
      text: `HRV ${input.hrvMs.toFixed(0)}ms · ${hrvQualifier}`,
      detail: `Heart-rate variability is ${input.hrvMs.toFixed(0)}ms vs your 30-day average of ${input.hrvBaseline30dMs.toFixed(0)}ms (${hrvPct >= 0 ? "+" : ""}${hrvPct.toFixed(0)}%). Higher usually means more recovered.`,
    });
  }
  if (input.restingHrBpm == null) {
    drivers.push({
      text: "No resting pulse for this day",
      detail: "No resting heart rate was recorded for this day, so it neither raised nor lowered the score.",
    });
  } else if (rhrDelta != null && rhrDelta > 0.03) {
    drivers.push({
      text: `Resting pulse ${input.restingHrBpm.toFixed(0)} · elevated`,
      detail: `Resting heart rate ${input.restingHrBpm.toFixed(0)} bpm is above your ${input.restingHrBaseline30dBpm.toFixed(0)} bpm baseline — often a sign of fatigue or oncoming illness.`,
    });
  }
  if (hrvDelta != null && rhrDelta != null && hrvDelta >= 0 && rhrDelta <= 0) {
    drivers.push({ text: "Recovery steady", detail: "HRV and resting pulse are both in your normal range." });
  }

  return { score: Math.round(clamp(raw)), drivers };
}
