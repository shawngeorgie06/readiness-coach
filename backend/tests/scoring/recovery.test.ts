import { describe, expect, it } from "vitest";
import { scoreRecovery } from "../../src/scoring/recovery.js";

describe("scoreRecovery", () => {
  it("scores high when HRV at/above baseline and RHR stable", () => {
    const result = scoreRecovery({
      hrvMs: 55,
      hrvBaseline30dMs: 50,
      restingHrBpm: 52,
      restingHrBaseline30dBpm: 54,
    });
    expect(result.score).toBeGreaterThanOrEqual(75);
  });

  it("scores low when HRV deeply suppressed and RHR elevated", () => {
    const result = scoreRecovery({
      hrvMs: 35,
      hrvBaseline30dMs: 50,
      restingHrBpm: 62,
      restingHrBaseline30dBpm: 54,
    });
    expect(result.score).toBeLessThanOrEqual(45);
    expect(result.drivers[0].text).toMatch(/^HRV \d+ms · below your normal$/);
    expect(result.drivers.some((d) => d.text.includes("Resting pulse"))).toBe(true);
  });

  const normalDay = { hrvMs: 50, hrvBaseline30dMs: 50, restingHrBpm: 54, restingHrBaseline30dBpm: 54 };

  it("scores missing HRV like a normal day and never shows it as a number", () => {
    const result = scoreRecovery({ ...normalDay, hrvMs: null });
    expect(result.score).toBe(scoreRecovery(normalDay).score);
    expect(result.drivers.map((d) => d.text)).toEqual(["No HRV reading for this day"]);
    expect(JSON.stringify(result.drivers)).not.toMatch(/\d+ ?ms/);
  });

  it("does not claim an average when there are no earlier HRV readings", () => {
    const result = scoreRecovery({ ...normalDay, hrvBaseline30dMs: null });
    expect(result.score).toBe(scoreRecovery(normalDay).score);
    expect(result.drivers.map((d) => d.text)).toEqual(["HRV 50ms · no average yet"]);
  });

  it("does not call the resting pulse normal when it was not recorded", () => {
    const result = scoreRecovery({ ...normalDay, restingHrBpm: null });
    expect(result.score).toBe(scoreRecovery(normalDay).score);
    expect(result.drivers.map((d) => d.text)).toEqual(["HRV 50ms · normal for you", "No resting pulse for this day"]);
  });
});
