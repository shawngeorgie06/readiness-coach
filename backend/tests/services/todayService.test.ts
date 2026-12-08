import { describe, expect, it } from "vitest";
import {
  aggregateBodyDaily,
  localDateStart,
  countConsecutiveHighStrain,
  historyDayInputs,
  parseRequestedDate,
  sleepBounds,
  sleepWindowForDate,
  summarizeSleep,
} from "../../src/services/todayService.js";

// Sleep-window anchoring is timezone-sensitive; pin the zone so the assertions
// deterministically distinguish local-noon from the old UTC-noon behavior.
process.env.TZ = "America/New_York";

describe("today aggregation helpers", () => {
  it("anchors the sleep window on the user's local noon via the tz offset", () => {
    // EDT (−240): the night for Jul 12 runs local noon Jul 11 → local noon Jul 12,
    // i.e. 16:00 UTC Jul 11 → 16:00 UTC Jul 12. Computed from the offset, so it
    // does not depend on the server's own timezone (Render runs in UTC).
    const edt = sleepWindowForDate(new Date("2026-07-12T00:00:00.000Z"), -240);
    expect(edt.start.toISOString()).toBe("2026-07-11T16:00:00.000Z");
    expect(edt.end.toISOString()).toBe("2026-07-12T16:00:00.000Z");
    expect(edt.end.getTime() - edt.start.getTime()).toBe(24 * 60 * 60 * 1000);

    // With no offset it falls back to plain UTC noon-to-noon (legacy behavior).
    const utc = sleepWindowForDate(new Date("2026-07-12T00:00:00.000Z"));
    expect(utc.end.toISOString()).toBe("2026-07-12T12:00:00.000Z");
  });

  it("keeps a full 7h52 Watch night in one day's bucket instead of leaking ~53m", () => {
    // Regression: an Apple Watch night of 01:00–08:52 EDT on Jul 15
    // (= 05:00–12:52 UTC), 7h52m asleep. The old UTC-noon boundary (12:00 UTC =
    // 08:00 EDT) sliced off the 08:00–08:52 tail into the NEXT day, surfacing a
    // phantom ~53-minute "night" for Jul 16.
    const tz = -240; // EDT
    const samples = [
      {
        startAt: new Date("2026-07-15T05:00:00.000Z"),
        endAt: new Date("2026-07-15T12:52:00.000Z"),
        metadata: { stage: "core" },
      },
    ];
    const jul15 = sleepWindowForDate(new Date("2026-07-15T00:00:00.000Z"), tz);
    const jul16 = sleepWindowForDate(new Date("2026-07-16T00:00:00.000Z"), tz);
    // The whole night lands on Jul 15; Jul 16 sees none of it.
    expect(summarizeSleep(samples, jul15.start, jul15.end).durationHours).toBeCloseTo(7.87, 1);
    expect(summarizeSleep(samples, jul16.start, jul16.end).durationHours).toBe(0);

    // Contrast: the old UTC-noon boundary leaks ~52m of the Jul 15 morning into
    // Jul 16 — reproducing the reported "53 minute" bug.
    const jul16Utc = sleepWindowForDate(new Date("2026-07-16T00:00:00.000Z"), 0);
    expect(summarizeSleep(samples, jul16Utc.start, jul16Utc.end).durationHours).toBeGreaterThan(0.5);
  });


  it("reports the most-recent reading as `latest`, distinct from the daily mean", () => {
    // Reproduces the reported HRV bug: 4 readings swinging 57→128 average to 82,
    // but the latest reading (what Apple Health's headline shows) is 92. The hero
    // stat must surface `latest`, not `avg`.
    const daily = aggregateBodyDaily([
      { type: "hrv_sdnn", startAt: new Date("2026-07-16T10:00:00.000Z"), value: 57 },
      { type: "hrv_sdnn", startAt: new Date("2026-07-16T12:00:00.000Z"), value: 128 },
      { type: "hrv_sdnn", startAt: new Date("2026-07-16T14:00:00.000Z"), value: 51 },
      { type: "hrv_sdnn", startAt: new Date("2026-07-16T16:00:00.000Z"), value: 92 },
    ]);
    expect(daily).toHaveLength(1);
    expect(daily[0].latest).toBe(92);
    expect(daily[0].avg).toBe(82);
    expect(daily[0].count).toBe(4);
  });

  it("picks `latest` by timestamp regardless of input ordering", () => {
    const daily = aggregateBodyDaily([
      { type: "resting_heart_rate", startAt: new Date("2026-07-16T18:00:00.000Z"), value: 54 },
      { type: "resting_heart_rate", startAt: new Date("2026-07-16T06:00:00.000Z"), value: 61 },
    ]);
    expect(daily[0].latest).toBe(54);
  });

  it("buckets samples by the user's local day, not UTC", () => {
    // 02:00 UTC Jul 17 is 22:00 EDT Jul 16 (tz −240). It must land on Jul 16,
    // matching what the user sees on their phone, not spill into Jul 17.
    const daily = aggregateBodyDaily(
      [{ type: "hrv_sdnn", startAt: new Date("2026-07-17T02:00:00.000Z"), value: 88 }],
      -240,
    );
    expect(daily).toHaveLength(1);
    expect(daily[0].date).toBe("2026-07-16");

    // With no offset the same sample buckets on the UTC day (legacy behavior).
    const utc = aggregateBodyDaily(
      [{ type: "hrv_sdnn", startAt: new Date("2026-07-17T02:00:00.000Z"), value: 88 }],
    );
    expect(utc[0].date).toBe("2026-07-17");
  });

  it("uses only asleep stages and calculates restorative sleep", () => {
    const start = new Date("2026-07-10T00:00:00.000Z");
    const end = new Date("2026-07-10T08:00:00.000Z");
    const summary = summarizeSleep([
      { startAt: start, endAt: new Date("2026-07-10T03:00:00.000Z"), metadata: { stage: "core" } },
      { startAt: new Date("2026-07-10T03:00:00.000Z"), endAt: new Date("2026-07-10T05:00:00.000Z"), metadata: { stage: "deep" } },
      { startAt: new Date("2026-07-10T05:00:00.000Z"), endAt: end, metadata: { stage: "rem" } },
      { startAt: start, endAt: end, metadata: { stage: "inBed" } },
    ], start, end);

    expect(summary).toEqual({ durationHours: 8, restorativeHours: 5 });
  });

  it("uses the full in-bed interval when HealthKit has only a partial staged fragment", () => {
    const start = new Date("2026-07-10T00:00:00.000Z");
    const end = new Date("2026-07-10T07:52:00.000Z");
    const summary = summarizeSleep([
      { startAt: start, endAt: end, metadata: { stage: "inBed" } },
      { startAt: new Date("2026-07-10T06:59:00.000Z"), endAt: end, metadata: { stage: "core" } },
    ], start, end);

    expect(summary).toEqual({ durationHours: 7.87, restorativeHours: 0 });
  });

  it("counts only an unbroken streak of high-strain days", () => {
    expect(countConsecutiveHighStrain([15, 14, 8, 16, 15])).toBe(2);
    expect(countConsecutiveHighStrain([15, 8])).toBe(0);
  });

  it("only accepts real YYYY-MM-DD dates", () => {
    expect(parseRequestedDate("2026-07-10")).toBe("2026-07-10");
    expect(() => parseRequestedDate("2026-02-30")).toThrow("date must be YYYY-MM-DD");
  });

  it("returns the earliest asleep start and latest asleep end in the window", () => {
    const winStart = new Date("2026-07-11T16:00:00.000Z");
    const winEnd = new Date("2026-07-12T16:00:00.000Z");
    const bounds = sleepBounds([
      { startAt: new Date("2026-07-12T04:12:00.000Z"), endAt: new Date("2026-07-12T05:00:00.000Z"), metadata: { stage: "core" } },
      { startAt: new Date("2026-07-12T05:00:00.000Z"), endAt: new Date("2026-07-12T07:20:00.000Z"), metadata: { stage: "rem" } },
      { startAt: new Date("2026-07-12T03:00:00.000Z"), endAt: new Date("2026-07-12T03:30:00.000Z"), metadata: { stage: "inBed" } },
    ], winStart, winEnd);
    expect(bounds.sleepStart).toBe("2026-07-12T04:12:00.000Z");
    expect(bounds.sleepEnd).toBe("2026-07-12T07:20:00.000Z");
  });

  it("clamps sleep bounds to the window edges", () => {
    const winStart = new Date("2026-07-11T16:00:00.000Z");
    const winEnd = new Date("2026-07-12T16:00:00.000Z");
    // A single asleep sample that spills past both edges of the window.
    const bounds = sleepBounds([
      { startAt: new Date("2026-07-11T14:00:00.000Z"), endAt: new Date("2026-07-12T18:00:00.000Z"), metadata: { stage: "core" } },
    ], winStart, winEnd);
    expect(bounds.sleepStart).toBe("2026-07-11T16:00:00.000Z");
    expect(bounds.sleepEnd).toBe("2026-07-12T16:00:00.000Z");
  });

  it("returns nulls when no asleep samples overlap the window", () => {
    const bounds = sleepBounds([], new Date("2026-07-11T16:00:00.000Z"), new Date("2026-07-12T16:00:00.000Z"));
    expect(bounds).toEqual({ sleepStart: null, sleepEnd: null });
  });
});

describe("localDateStart", () => {
  it("anchors the day to the caller's timezone, not UTC", () => {
    // EDT is UTC-4, so local midnight on Aug 24 is 04:00Z the same day.
    expect(localDateStart("2026-08-24", -240).toISOString()).toBe("2026-08-24T04:00:00.000Z");
  });

  it("treats a zero offset as plain UTC", () => {
    expect(localDateStart("2026-08-24", 0).toISOString()).toBe("2026-08-24T00:00:00.000Z");
  });

  it("keeps an evening workout inside the requested local day", () => {
    // The regression: a 19:41 EDT workout ends 00:11Z the NEXT UTC day. The
    // window used to close at 2026-08-25T00:00Z and dropped it, so anything
    // finished after 8pm was invisible until tomorrow.
    const end = new Date(localDateStart("2026-08-24", -240).getTime() + 24 * 60 * 60 * 1000);
    const workoutEndsAt = new Date("2026-08-25T00:11:00.000Z");
    expect(workoutEndsAt.getTime()).toBeLessThan(end.getTime());
  });
});

describe("historyDayInputs", () => {
  const at = (iso: string) => new Date(iso);

  it("files the night before, the scored vitals and the local day's strain under each day", () => {
    // EDT (−240): Oct 21 runs 04:00Z Oct 21 → 04:00Z Oct 22; its night ends at 16:00Z Oct 21.
    // Vitals follow the scorer's UTC day, so the 01:00Z Oct 22 reading belongs to Oct 22.
    const inputs = historyDayInputs(["2026-10-20", "2026-10-21"], {
      sleep: [
        { startAt: at("2026-10-21T03:00:00Z"), endAt: at("2026-10-21T07:00:00Z"), metadata: { stage: "core" } },
        { startAt: at("2026-10-21T07:00:00Z"), endAt: at("2026-10-21T10:30:00Z"), metadata: { stage: "deep" } },
      ],
      hrv: [
        { startAt: at("2026-10-21T09:00:00Z"), value: 44 },
        { startAt: at("2026-10-21T12:00:00Z"), value: 41.26 },
        // Evening of Oct 21 in EDT, but the scorer files it under Oct 22.
        { startAt: at("2026-10-22T01:00:00Z"), value: 39 },
        { startAt: at("2026-10-21T13:00:00Z"), value: null },
      ],
      restingHr: [{ startAt: at("2026-10-20T12:00:00Z"), value: 54 }],
      workouts: [
        { endAt: at("2026-10-21T22:00:00Z"), strain: 9.5 },
        { endAt: at("2026-10-22T03:30:00Z"), strain: 6 },
        { endAt: at("2026-10-22T05:00:00Z"), strain: 12 },
      ],
    }, -240);

    expect(inputs.get("2026-10-21")).toEqual({ sleepHours: 7.5, hrvMs: 41.3, restingHrBpm: null, strain: 15.5 });
    expect(inputs.get("2026-10-20")).toEqual({ sleepHours: null, hrvMs: null, restingHrBpm: 54, strain: 0 });
  });

  it("returns an entry for every requested day, even with no data", () => {
    const inputs = historyDayInputs(["2026-10-01"], { sleep: [], hrv: [], restingHr: [], workouts: [] });
    expect([...inputs.keys()]).toEqual(["2026-10-01"]);
    expect(inputs.get("2026-10-01")).toEqual({ sleepHours: null, hrvMs: null, restingHrBpm: null, strain: 0 });
  });
});
