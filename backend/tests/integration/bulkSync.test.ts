import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { prisma } from "../../src/db.js";
import { applySync } from "../../src/services/syncService.js";
import { getReadinessHistory } from "../../src/services/todayService.js";
import { AccountDeletedError, deleteUser } from "../../src/services/userService.js";
import { resetTestDatabase } from "../helpers/testDatabase.js";

const USER_ID = "bulk-user";
const DEFAULTS = { restingHrBpm: 55, maxHrBpm: 190 };
const SAMPLE_COUNT = 3_000;

/** A day of dense Watch heart-rate data, the shape a backfill chunk actually has. */
function buildSamples(count: number, valueOffset = 0) {
  const base = Date.parse("2026-07-01T00:00:00.000Z");
  return Array.from({ length: count }, (_, index) => {
    const at = new Date(base + index * 1_000).toISOString();
    return {
      hkUuid: `hr-${index}`,
      type: "heart_rate" as const,
      startAt: at,
      endAt: at,
      value: 60 + (index % 40) + valueOffset,
      unit: "count/min",
      metadata: { source: "watch", index },
    };
  });
}

function buildWorkouts(count: number, durationOffset = 0) {
  const base = Date.parse("2026-07-01T12:00:00.000Z");
  return Array.from({ length: count }, (_, index) => ({
    hkUuid: `workout-${index}`,
    sport: "running",
    startAt: new Date(base + index * 3_600_000).toISOString(),
    endAt: new Date(base + index * 3_600_000 + 1_800_000).toISOString(),
    durationMin: 30 + durationOffset,
    avgHrBpm: 150,
    calories: 300,
  }));
}

beforeEach(async () => {
  await resetTestDatabase();
});

afterAll(async () => {
  await prisma.$disconnect();
});

describe("applySync at backfill volume", () => {
  it("inserts a large batch, then re-applies it without duplicating rows", async () => {
    const first = await applySync(
      {
        userId: USER_ID,
        samples: buildSamples(SAMPLE_COUNT),
        workouts: buildWorkouts(20),
      },
      DEFAULTS,
    );

    expect(first).toEqual({ ok: true, samples: SAMPLE_COUNT, workouts: 20 });
    expect(await prisma.healthSample.count({ where: { userId: USER_ID } })).toBe(
      SAMPLE_COUNT,
    );
    expect(await prisma.workout.count({ where: { userId: USER_ID } })).toBe(20);

    // The same UUIDs with changed values: an upsert, not a second insert.
    await applySync(
      {
        userId: USER_ID,
        samples: buildSamples(SAMPLE_COUNT, 5),
        workouts: buildWorkouts(20, 15),
      },
      DEFAULTS,
    );

    expect(await prisma.healthSample.count({ where: { userId: USER_ID } })).toBe(
      SAMPLE_COUNT,
    );
    expect(await prisma.workout.count({ where: { userId: USER_ID } })).toBe(20);

    const updated = await prisma.healthSample.findUnique({
      where: { userId_hkUuid: { userId: USER_ID, hkUuid: "hr-7" } },
    });
    expect(updated?.value).toBe(60 + 7 + 5);
    expect(updated?.metadata).toEqual({ source: "watch", index: 7 });

    const workout = await prisma.workout.findUnique({
      where: { userId_hkUuid: { userId: USER_ID, hkUuid: "workout-3" } },
    });
    expect(workout?.durationMin).toBe(45);
    // Strain is recomputed from the new duration rather than left stale.
    expect(workout?.strain).toBeGreaterThan(0);
  });

  it("recomputes history after late samples and ignores an older computation written after sync", async () => {
    const date = "2026-07-01";
    const where = { userId_date: { userId: USER_ID, date: new Date(date) } };
    await applySync({ userId: USER_ID, samples: buildSamples(1), workouts: [] }, DEFAULTS);
    const before = await getReadinessHistory(USER_ID, 1, date);
    const oldScore = await prisma.dailyScore.findUniqueOrThrow({ where });

    const lateSample = {
      hkUuid: "late-sleep",
      type: "sleep_analysis" as const,
      startAt: "2026-07-01T00:00:00.000Z",
      endAt: "2026-07-01T08:00:00.000Z",
      metadata: { stage: "core" },
    };
    const late = { userId: USER_ID, samples: [lateSample], workouts: [] };
    await applySync(late, DEFAULTS);

    // A score calculation that read the old inputs may finish after the upload.
    await prisma.dailyScore.update({
      where,
      data: { healthRevision: oldScore.healthRevision, sleepScore: oldScore.sleepScore },
    });
    const after = await getReadinessHistory(USER_ID, 1, date);
    expect(after.data[0]?.sleepScore).toBeGreaterThan(before.data[0]!.sleepScore);
    const freshScore = await prisma.dailyScore.findUniqueOrThrow({ where });
    expect(freshScore.healthRevision).toBeGreaterThan(oldScore.healthRevision);

    await applySync(late, DEFAULTS);
    expect(await getReadinessHistory(USER_ID, 1, date)).toEqual(after);
    expect(await prisma.dailyScore.findUniqueOrThrow({ where })).toEqual(freshScore);
  });

  it("keeps older cached rows after recent changes and invalidates the affected dates", async () => {
    await applySync({ userId: USER_ID, samples: buildSamples(1), workouts: [] }, DEFAULTS);
    await getReadinessHistory(USER_ID, 8, "2026-07-08");
    const before = await prisma.dailyScore.findMany({ where: { userId: USER_ID }, orderBy: { date: "asc" } });
    expect(before).toHaveLength(8);
    const workouts = buildWorkouts(1).map((workout) => ({
      ...workout,
      startAt: "2026-07-07T12:00:00.000Z",
      endAt: "2026-07-07T12:30:00.000Z",
    }));
    const payload = { userId: USER_ID, samples: [], workouts };

    await applySync(payload, DEFAULTS);
    const existingUser = await prisma.user.findUniqueOrThrow({ where: { id: USER_ID } });
    const promoted = await prisma.dailyScore.findMany({
      where: { userId: USER_ID, healthRevision: existingUser.healthRevision },
      orderBy: { date: "asc" },
    });
    expect(promoted.map((row) => row.date.toISOString().slice(0, 10))).toEqual([
      "2026-07-01", "2026-07-02", "2026-07-03", "2026-07-04", "2026-07-05", "2026-07-06",
    ]);
    expect(promoted.map((row) => row.updatedAt)).toEqual(before.slice(0, 6).map((row) => row.updatedAt));

    await getReadinessHistory(USER_ID, 8, "2026-07-08");
    await applySync(payload, DEFAULTS);
    expect(await prisma.user.findUniqueOrThrow({ where: { id: USER_ID } })).toEqual(existingUser);

    const [workout] = workouts;
    await applySync({ ...payload, workouts: [{ ...workout!, durationMin: 40 }] }, DEFAULTS);
    expect((await prisma.user.findUniqueOrThrow({ where: { id: USER_ID } })).healthRevision)
      .toBe(existingUser.healthRevision + 1);
  });

  it.each([
    ["01:59:59", false],
    ["02:00:01", true],
  ])("promotes only scores outside the latest sleep window at %s UTC", async (time, shouldPromote) => {
    const date = "2026-07-01";
    await applySync({ userId: USER_ID, samples: buildSamples(1), workouts: [] }, DEFAULTS);
    await getReadinessHistory(USER_ID, 1, date, -840);

    const at = `2026-07-02T${time}.000Z`;
    await applySync({
      userId: USER_ID,
      samples: [{
        hkUuid: "boundary-sleep",
        type: "sleep_analysis",
        startAt: at,
        endAt: "2026-07-02T03:00:00.000Z",
        metadata: { stage: "core" },
      }],
      workouts: [],
    }, DEFAULTS);

    const user = await prisma.user.findUniqueOrThrow({ where: { id: USER_ID } });
    const score = await prisma.dailyScore.findUniqueOrThrow({
      where: { userId_date: { userId: USER_ID, date: new Date(date) } },
    });
    expect(score.healthRevision === user.healthRevision).toBe(shouldPromote);
  });

  it("cannot recreate an account when an upload overlaps deletion", async () => {
    const payload = { userId: USER_ID, samples: buildSamples(1), workouts: [] };
    await applySync(payload, DEFAULTS);
    const [, upload] = await Promise.allSettled([
      deleteUser(USER_ID),
      applySync({ ...payload, samples: buildSamples(SAMPLE_COUNT) }, DEFAULTS),
    ]);

    if (upload.status === "rejected") expect(upload.reason).toBeInstanceOf(AccountDeletedError);
    expect(await prisma.user.findUnique({ where: { id: USER_ID } })).toBeNull();
    expect(await prisma.healthSample.count({ where: { userId: USER_ID } })).toBe(0);
    await expect(applySync(payload, DEFAULTS)).rejects.toBeInstanceOf(AccountDeletedError);
  });

  it("preserves timestamps, nulls and absent metadata exactly", async () => {
    await applySync(
      {
        userId: USER_ID,
        samples: [
          {
            hkUuid: "sleep-core",
            type: "sleep_analysis",
            startAt: "2026-07-09T22:00:00.000Z",
            endAt: "2026-07-10T02:30:45.123Z",
            metadata: { stage: "core" },
          },
          {
            hkUuid: "hrv-no-unit",
            type: "hrv_sdnn",
            startAt: "2026-07-09T07:00:00.000Z",
            endAt: "2026-07-09T07:00:00.000Z",
            value: 48,
          },
        ],
        workouts: [],
      },
      DEFAULTS,
    );

    const sleep = await prisma.healthSample.findUnique({
      where: { userId_hkUuid: { userId: USER_ID, hkUuid: "sleep-core" } },
    });
    expect(sleep?.startAt.toISOString()).toBe("2026-07-09T22:00:00.000Z");
    expect(sleep?.endAt.toISOString()).toBe("2026-07-10T02:30:45.123Z");
    expect(sleep?.value).toBeNull();
    expect(sleep?.unit).toBeNull();

    const hrv = await prisma.healthSample.findUnique({
      where: { userId_hkUuid: { userId: USER_ID, hkUuid: "hrv-no-unit" } },
    });
    expect(hrv?.metadata).toBeNull();
    expect(hrv?.unit).toBeNull();
  });

  it("creates the user row when a sync arrives before any other write", async () => {
    await applySync(
      { userId: "brand-new-user", samples: buildSamples(3), workouts: [] },
      DEFAULTS,
    );

    expect(
      await prisma.user.findUnique({ where: { id: "brand-new-user" } }),
    ).not.toBeNull();
  });
});
