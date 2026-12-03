import { describe, expect, it } from "vitest";
import { createPlanSchema, isoDay, listPlansQuery, updatePlanSchema } from "../../src/services/planService.js";

describe("planned session validation", () => {
  it("accepts only real calendar days", () => {
    expect(isoDay.safeParse("2026-10-25").success).toBe(true);
    expect(isoDay.safeParse("2026-02-30").success).toBe(false);
    expect(isoDay.safeParse("2026-10-25T00:00:00Z").success).toBe(false);
  });

  it("trims titles and bounds minutes and effort", () => {
    const base = { date: "2026-10-25", title: " Hard intervals ", minutes: 52, effort: "hard" };
    expect(createPlanSchema.parse(base).title).toBe("Hard intervals");
    expect(createPlanSchema.safeParse({ ...base, title: "   " }).success).toBe(false);
    expect(createPlanSchema.safeParse({ ...base, title: "a".repeat(61) }).success).toBe(false);
    expect(createPlanSchema.safeParse({ ...base, minutes: 4 }).success).toBe(false);
    expect(createPlanSchema.safeParse({ ...base, minutes: 601 }).success).toBe(false);
    expect(createPlanSchema.safeParse({ ...base, minutes: 30.5 }).success).toBe(false);
    expect(createPlanSchema.safeParse({ ...base, effort: "moderate" }).success).toBe(false);
  });

  it("takes a move, an undo or a keep, and nothing unknown or empty", () => {
    expect(updatePlanSchema.safeParse({ date: "2026-10-25", movedFrom: "2026-10-24" }).success).toBe(true);
    expect(updatePlanSchema.safeParse({ date: "2026-10-24", movedFrom: null }).success).toBe(true);
    expect(updatePlanSchema.safeParse({ kept: true }).success).toBe(true);
    expect(updatePlanSchema.safeParse({}).success).toBe(false);
    expect(updatePlanSchema.safeParse({ userId: "someone-else" }).success).toBe(false);
  });

  it("lists at most 93 days, in order", () => {
    expect(listPlansQuery.safeParse({ from: "2026-10-01", to: "2026-10-31" }).success).toBe(true);
    expect(listPlansQuery.safeParse({ from: "2026-10-31", to: "2026-10-01" }).success).toBe(false);
    expect(listPlansQuery.safeParse({ from: "2026-01-01", to: "2026-12-31" }).success).toBe(false);
    expect(listPlansQuery.safeParse({ from: "2026-10-01" }).success).toBe(false);
  });
});
