import { prisma } from "../db.js";
import { rollingMean, stddev } from "../scoring/baselines.js";
import { computeReadiness } from "../scoring/readiness.js";
import type { PillarScore } from "../scoring/types.js";
import { getAdvisorNote, type AdvisorNote } from "./advisorService.js";
import { buildBaselines, type TodayBaselines } from "./todayBaselines.js";

export interface TodayResponse {
  date: string;
  readiness: number;
  decision: "push" | "maintain" | "recover";
  calibrating: boolean;
  pillars: {
    sleep: PillarScore;
    recovery: PillarScore;
    load: PillarScore;
  };
  overridesApplied: string[];
  confidence: "high" | "low";
  missing: string[];
  /** True when the requested day's night hasn't happened yet (the user hasn't
   *  slept it), so the score returned reflects the last completed night. The
   *  client shows "Haven't slept yet" for the sleep tile in this state. */
  sleepPending: boolean;
  advisor: AdvisorNote;
  /** Additive: 30-day normals, neutral bands and 14-day series for the Today comparison rows. */
  baselines: TodayBaselines;
}

export interface SleepSample {
  startAt: Date;
  endAt: Date;
  metadata?: unknown;
}

export interface SleepSummary {
  durationHours: number;
  restorativeHours: number;
}

export interface SleepStageHours {
  deep: number;
  rem: number;
  core: number;
  awake: number;
}

export class UserNotFoundError extends Error {
  constructor(userId: string) {
    super(`User ${userId} was not found`);
  }
}

const DAY_MS = 24 * 60 * 60 * 1000;

function clampNonNegative(value: number): number {
  return Number.isFinite(value) ? Math.max(0, value) : 0;
}

function round(value: number, digits = 2): number {
  const factor = 10 ** digits;
  return Math.round(value * factor) / factor;
}

function sleepStage(metadata: unknown): string {
  if (metadata == null || typeof metadata !== "object" || Array.isArray(metadata)) {
    return "";
  }

  const record = metadata as Record<string, unknown>;
  return [record.stage, record.sleepStage, record.category, record.value]
    .find((value) => typeof value === "string")
    ?.toString()
    .toLowerCase()
    .replaceAll(" ", "") ?? "";
}

/** A sample resolved to its stage and clamped to the sleep window. */
interface WindowedSample {
  stage: string;
  start: number;
  end: number;
  overlapMs: number;
}

/**
 * Resolve each sample's stage once and clamp it to [windowStart, windowEnd].
 * Every sleep aggregation shares this pass; each consumer applies its own
 * stage filter and accumulation over the result.
 */
function windowedSamples(samples: SleepSample[], windowStart: Date, windowEnd: Date): WindowedSample[] {
  const ws = windowStart.getTime();
  const we = windowEnd.getTime();
  return samples.map((sample) => {
    const start = Math.max(sample.startAt.getTime(), ws);
    const end = Math.min(sample.endAt.getTime(), we);
    return { stage: sleepStage(sample.metadata), start, end, overlapMs: Math.max(0, end - start) };
  });
}

/** Duration of the union of intervals, preventing overlapping Health records from double-counting. */
function unionDuration(intervals: Array<Pick<WindowedSample, "start" | "end">>): number {
  const sorted = intervals
    .filter(({ end, start }) => end > start)
    .sort((a, b) => a.start - b.start);
  let total = 0;
  let currentStart: number | undefined;
  let currentEnd: number | undefined;

  for (const interval of sorted) {
    if (currentStart === undefined || currentEnd === undefined) {
      currentStart = interval.start;
      currentEnd = interval.end;
      continue;
    }
    if (interval.start > currentEnd) {
      total += currentEnd - currentStart;
      currentStart = interval.start;
      currentEnd = interval.end;
    } else {
      currentEnd = Math.max(currentEnd, interval.end);
    }
  }
  return total + (currentStart === undefined || currentEnd === undefined ? 0 : currentEnd - currentStart);
}

/** Aggregate a sleep window, falling back to the Watch's in-bed interval when staged sleep is incomplete. */
export function summarizeSleep(
  samples: SleepSample[],
  windowStart: Date,
  windowEnd: Date,
): SleepSummary {
  const windowed = windowedSamples(samples, windowStart, windowEnd);
  const asleep = windowed.filter(({ stage }) => !stage.includes("awake") && !stage.includes("inbed"));
  const inBed = windowed.filter(({ stage }) => stage.includes("inbed"));
  const asleepMs = unionDuration(asleep);
  const inBedMs = unionDuration(inBed);
  const restorativeMs = unionDuration(asleep.filter(({ stage }) => stage.includes("deep") || stage.includes("rem")));

  // Some Watch/Health sources publish a complete in-bed interval before their
  // detailed stages arrive. Counting only the small staged fragment turns a
  // full night into e.g. "53m". Prefer the complete interval in that case.
  const durationMs = asleepMs > 0 && asleepMs >= inBedMs * 0.6 ? asleepMs : Math.max(asleepMs, inBedMs);

  return {
    durationHours: round(durationMs / (60 * 60 * 1000)),
    restorativeHours: round(restorativeMs / (60 * 60 * 1000)),
  };
}

/** Break a sleep window into hours per stage (deep/rem/core/awake). */
export function summarizeSleepStages(
  samples: SleepSample[],
  windowStart: Date,
  windowEnd: Date,
): SleepStageHours {
  const ms: SleepStageHours = { deep: 0, rem: 0, core: 0, awake: 0 };

  for (const { stage, overlapMs } of windowedSamples(samples, windowStart, windowEnd)) {
    if (stage.includes("inbed") || overlapMs === 0) continue;

    if (stage.includes("awake")) ms.awake += overlapMs;
    else if (stage.includes("deep")) ms.deep += overlapMs;
    else if (stage.includes("rem")) ms.rem += overlapMs;
    else ms.core += overlapMs; // core + unspecified "asleep"
  }

  const toHours = (value: number) => round(value / (60 * 60 * 1000));
  return { deep: toHours(ms.deep), rem: toHours(ms.rem), core: toHours(ms.core), awake: toHours(ms.awake) };
}

/** Ordered stage segments for a hypnogram (excludes in-bed placeholders). */
export function sleepTimeline(
  samples: SleepSample[],
  windowStart: Date,
  windowEnd: Date,
): Array<{ stage: "deep" | "rem" | "core" | "awake"; startAt: string; endAt: string; hours: number }> {
  const out: Array<{ stage: "deep" | "rem" | "core" | "awake"; startAt: string; endAt: string; hours: number }> = [];
  for (const { stage, start, end, overlapMs } of windowedSamples(samples, windowStart, windowEnd)) {
    if (overlapMs <= 0 || stage.includes("inbed")) continue;
    let label: "deep" | "rem" | "core" | "awake";
    if (stage.includes("awake")) label = "awake";
    else if (stage.includes("deep")) label = "deep";
    else if (stage.includes("rem")) label = "rem";
    else label = "core";
    out.push({
      stage: label,
      startAt: new Date(start).toISOString(),
      endAt: new Date(end).toISOString(),
      hours: round(overlapMs / (60 * 60 * 1000)),
    });
  }
  return out;
}

/** Earliest asleep-sample start and latest asleep-sample end within a night. */
export function sleepBounds(
  samples: SleepSample[],
  windowStart: Date,
  windowEnd: Date,
): { sleepStart: string | null; sleepEnd: string | null } {
  let start: number | null = null;
  let end: number | null = null;
  for (const { stage, start: s, end: e, overlapMs } of windowedSamples(samples, windowStart, windowEnd)) {
    if (stage.includes("awake") || stage.includes("inbed") || overlapMs === 0) continue;
    if (start === null || s < start) start = s;
    if (end === null || e > end) end = e;
  }
  return {
    sleepStart: start === null ? null : new Date(start).toISOString(),
    sleepEnd: end === null ? null : new Date(end).toISOString(),
  };
}

/**
 * A night's sleep window runs from noon on the previous calendar day through
 * noon on the requested day, anchored in the USER's timezone (not the server's).
 * Noon is chosen because nobody is asleep then, so a whole night always lands in
 * one bucket — a late wake-up can't spill the tail into the next day.
 *
 * `tzOffsetMinutes` is the user's local offset from UTC in minutes (EDT = −240),
 * as reported by the device. Default 0 (UTC) preserves the historical behaviour
 * when a client omits it. the server runs in UTC, so without this the boundary was
 * noon UTC = 8am Eastern, splitting nights and producing phantom ~53m "nights".
 */
export function sleepWindowForDate(date: Date, tzOffsetMinutes = 0): { start: Date; end: Date } {
  const noonUtc = Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate(), 12, 0, 0, 0);
  const offset = Math.max(-14 * 60, Math.min(14 * 60, tzOffsetMinutes));
  const end = new Date(noonUtc - offset * 60_000);
  const start = new Date(end.getTime() - DAY_MS);
  return { start, end };
}

export function parseRequestedDate(value: unknown): string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new Error("date must be YYYY-MM-DD");
  }
  const parsed = new Date(`${value}T00:00:00.000Z`);
  if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) {
    throw new Error("date must be YYYY-MM-DD");
  }
  return value;
}

/** v1 defaults to the calendar date on the API server, rather than UTC. */
export function defaultRequestedDate(now = new Date()): string {
  const year = now.getFullYear();
  const month = String(now.getMonth() + 1).padStart(2, "0");
  const day = String(now.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export function dateStart(date: string): Date {
  return new Date(`${parseRequestedDate(date)}T00:00:00.000Z`);
}

/// Midnight of `date` in a caller whose UTC offset is `tzOffsetMinutes`
/// (local − UTC, so EDT is −240), expressed as an instant.
export function localDateStart(date: string, tzOffsetMinutes: number): Date {
  return new Date(dateStart(date).getTime() - tzOffsetMinutes * 60_000);
}

function addDays(date: Date, days: number): Date {
  return new Date(date.getTime() + days * DAY_MS);
}

function average(values: Array<number | null | undefined>, fallback: number): number {
  const usable = values.filter((value): value is number =>
    typeof value === "number" && Number.isFinite(value),
  );
  return usable.length === 0 ? fallback : rollingMean(usable, usable.length);
}

function latestInWindow<T extends { startAt: Date; value: number | null }>(
  samples: T[],
  start: Date,
  end: Date,
): number | undefined {
  return samples
    .filter((sample) =>
      sample.startAt >= start && sample.startAt < end && sample.value != null,
    )
    .sort((a, b) => b.startAt.getTime() - a.startAt.getTime())[0]?.value ?? undefined;
}

function dailyStrain(
  workouts: Array<{ endAt: Date; strain: number }>,
  start: Date,
  days: number,
): number[] {
  return Array.from({ length: days }, (_, index) => {
    const dayStart = addDays(start, index);
    const dayEnd = addDays(dayStart, 1);
    return workouts
      .filter((workout) => workout.endAt >= dayStart && workout.endAt < dayEnd)
      .reduce((total, workout) => total + workout.strain, 0);
  });
}

export function countConsecutiveHighStrain(dailyTotals: number[]): number {
  let count = 0;
  for (let index = dailyTotals.length - 1; index >= 0; index -= 1) {
    if (dailyTotals[index] < 14) break;
    count += 1;
  }
  return count;
}

function sleepHistory(
  samples: SleepSample[],
  targetStart: Date,
  days: number,
  tzOffsetMinutes = 0,
): SleepSummary[] {
  return Array.from({ length: days }, (_, index) => {
    const date = addDays(targetStart, index - (days - 1));
    const window = sleepWindowForDate(date, tzOffsetMinutes);
    return summarizeSleep(samples, window.start, window.end);
  });
}

async function daysOfHistory(userId: string, date: Date): Promise<number> {
  const [sample, workout] = await Promise.all([
    prisma.healthSample.findFirst({ where: { userId }, orderBy: { startAt: "asc" } }),
    prisma.workout.findFirst({ where: { userId }, orderBy: { startAt: "asc" } }),
  ]);
  const first = [sample?.startAt, workout?.startAt]
    .filter((value): value is Date => value != null)
    .sort((a, b) => a.getTime() - b.getTime())[0];
  return first == null ? 0 : Math.max(1, Math.floor((date.getTime() - first.getTime()) / DAY_MS) + 1);
}

/** The night's window is still open and holds no real sleep yet. */
function nightIsPending(windowEnd: Date, durationHours: number): boolean {
  return Date.now() < windowEnd.getTime() && durationHours < 1;
}

/** Deterministic score for a date: compute, persist the DailyScore, and return the response minus the advisor note. */
export async function computeScore(
  userId: string,
  requestedDate = defaultRequestedDate(),
  tzOffsetMinutes = 0,
  allowPendingFallback = true,
): Promise<Omit<TodayResponse, "advisor">> {
  const date = parseRequestedDate(requestedDate);
  const targetStart = dateStart(date);
  const targetEnd = addDays(targetStart, 1);
  const sleepWindow = sleepWindowForDate(targetStart, tzOffsetMinutes);

  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (user == null) throw new UserNotFoundError(userId);

  const [sleepSamples, hrvSamples, rhrSamples, hrSamples, workouts, historyDays] = await Promise.all([
    prisma.healthSample.findMany({
      where: {
        userId,
        type: "sleep_analysis",
        startAt: { lt: sleepWindow.end },
        endAt: { gt: addDays(sleepWindow.start, -31) },
      },
      orderBy: { startAt: "asc" },
    }),
    prisma.healthSample.findMany({
      where: { userId, type: "hrv_sdnn", startAt: { gte: addDays(targetStart, -30), lt: targetEnd } },
      // hkUuid breaks ties so History reports the same reading the score used.
      orderBy: [{ startAt: "asc" }, { hkUuid: "asc" }],
    }),
    prisma.healthSample.findMany({
      where: { userId, type: "resting_heart_rate", startAt: { gte: addDays(targetStart, -30), lt: targetEnd } },
      orderBy: [{ startAt: "asc" }, { hkUuid: "asc" }],
    }),
    prisma.healthSample.findMany({
      where: { userId, type: "heart_rate", startAt: { gte: sleepWindow.start, lt: sleepWindow.end } },
      orderBy: { startAt: "asc" },
    }),
    prisma.workout.findMany({
      where: { userId, endAt: { gte: addDays(targetStart, -28), lt: targetStart } },
      orderBy: { endAt: "asc" },
    }),
    daysOfHistory(userId, targetStart),
  ]);

  // 31 nights: the scoring reads only the last 8 (unchanged); baselines use the
  // prior 30 plus the last 14 for the series.
  const allSummaries = sleepHistory(sleepSamples, targetStart, 31, tzOffsetMinutes);
  const summaries = allSummaries.slice(-8);
  const lastNight = summaries.at(-1) ?? { durationHours: 0, restorativeHours: 0 };

  // "Haven't slept yet": if the requested night is still in progress (its window
  // hasn't ended) and no real sleep has landed in it, fall back to the previous
  // completed night so the score reflects a real night, and flag it so the
  // client shows "Haven't slept yet" for the sleep tile instead of ~0h.
  if (allowPendingFallback && nightIsPending(sleepWindow.end, lastNight.durationHours)) {
    const previousDate = addDays(targetStart, -1).toISOString().slice(0, 10);
    const previous = await computeScore(userId, previousDate, tzOffsetMinutes, false);
    return { ...previous, sleepPending: true };
  }
  const recentSleep = summaries.slice(-7).map((summary) => summary.durationHours);
  const sleepDebtHours = recentSleep.reduce(
    (debt, duration) => debt + Math.max(0, user.sleepNeedHours - duration),
    0,
  );

  const currentHrv = latestInWindow(hrvSamples, targetStart, targetEnd);
  const hrvHistory = hrvSamples
    .filter((sample) => sample.startAt < targetStart)
    .map((sample) => sample.value)
    .filter((value): value is number => value != null);
  const currentRhr = latestInWindow(rhrSamples, targetStart, targetEnd);
  const rhrHistory = rhrSamples
    .filter((sample) => sample.startAt < targetStart)
    .map((sample) => sample.value)
    .filter((value): value is number => value != null);

  const hrvBaseline = hrvHistory.length > 0 ? average(hrvHistory, 0) : null;
  const rhrBaseline = average(rhrHistory, currentRhr ?? 60);
  const overnightHr = average(hrSamples.map((sample) => sample.value), Number.NaN);

  const strain28d = dailyStrain(workouts, addDays(targetStart, -28), 28);
  const strain7d = strain28d.slice(-7);
  const sevenDayAverage = average(strain7d, 0);
  const chronicAverage = average(strain28d, 0);
  const acuteChronicRatio = chronicAverage > 0 ? sevenDayAverage / chronicAverage : 1;

  const dailyLatest = (samples: typeof hrvSamples): Array<number | null> =>
    Array.from({ length: 14 }, (_, index) => {
      const dayStart = addDays(targetStart, index - 13);
      return latestInWindow(samples, dayStart, addDays(dayStart, 1)) ?? null;
    });
  const baselines = buildBaselines({
    hrvToday: currentHrv ?? null,
    hrvBaseline,
    hrvDaily14: dailyLatest(hrvSamples),
    rhrToday: currentRhr ?? null,
    rhrBaseline: rhrHistory.length > 0 ? rhrBaseline : null,
    rhrDaily14: dailyLatest(rhrSamples),
    sleepToday: lastNight.durationHours > 0 ? lastNight.durationHours : null,
    sleepPrior30: allSummaries.slice(0, -1).map((summary) => summary.durationHours),
    sleepDaily14: allSummaries.slice(-14).map((summary) => (summary.durationHours > 0 ? summary.durationHours : null)),
    sleepNeedHours: user.sleepNeedHours,
    load7dToday: sevenDayAverage,
    load28dAvg: chronicAverage,
    strain28d,
  });

  const readiness = computeReadiness({
    sleep: {
      durationHours: clampNonNegative(lastNight.durationHours),
      needHours: user.sleepNeedHours,
      restorativeHours: clampNonNegative(lastNight.restorativeHours),
      sleepDebtHours: round(sleepDebtHours),
      consistencyStdHours: round(stddev(recentSleep)),
    },
    recovery: {
      hrvMs: currentHrv ?? null,
      hrvBaseline30dMs: hrvBaseline,
      restingHrBpm: currentRhr ?? null,
      restingHrBaseline30dBpm: rhrBaseline,
      ...(Number.isFinite(overnightHr) ? { overnightHrBpm: overnightHr } : {}),
    },
    load: {
      yesterdayStrain: strain28d.at(-1) ?? 0,
      strain7dAvg: sevenDayAverage,
      acuteChronicRatio,
    },
    meta: {
      daysOfHistory: historyDays,
      consecutiveHighStrainDays: countConsecutiveHighStrain(strain28d),
    },
  });

  const missing: string[] = [];
  if (lastNight.durationHours <= 0) missing.push("sleep");
  if (currentHrv == null) missing.push("hrv");
  if (currentRhr == null) missing.push("resting_heart_rate");

  // Capture the revision before reading inputs. A concurrent upload can make
  // this result old, but can never cause it to be stored under the new revision.
  const scoreFields = {
    healthRevision: user.healthRevision,
    sleepScore: readiness.sleep.score,
    recoveryScore: readiness.recovery.score,
    loadScore: readiness.load.score,
    readiness: readiness.readiness,
    decision: readiness.decision,
    overrides: readiness.overridesApplied,
    calibrating: readiness.calibrating,
    drivers: {
      sleep: readiness.sleep.drivers,
      recovery: readiness.recovery.drivers,
      load: readiness.load.drivers,
    },
  };
  await prisma.dailyScore.upsert({
    where: { userId_date: { userId, date: targetStart } },
    create: { userId, date: targetStart, ...scoreFields },
    update: scoreFields,
  });

  const response: Omit<TodayResponse, "advisor"> = {
    date,
    readiness: readiness.readiness,
    decision: readiness.decision,
    calibrating: readiness.calibrating,
    pillars: { sleep: readiness.sleep, recovery: readiness.recovery, load: readiness.load },
    overridesApplied: readiness.overridesApplied,
    confidence: missing.length === 0 ? "high" : "low",
    missing,
    sleepPending: false,
    baselines,
  };
  return response;
}

/** Compute today's deterministic score and attach the strict advisor note. */
export async function getToday(
  userId: string,
  requestedDate = defaultRequestedDate(),
  tzOffsetMinutes = 0,
): Promise<TodayResponse> {
  const response = await computeScore(userId, requestedDate, tzOffsetMinutes);
  const advisor = await getAdvisorNote(userId, dateStart(response.date), response);
  return { ...response, advisor };
}

export interface ReadinessHistoryPoint {
  date: string;
  readiness: number;
  decision: "push" | "maintain" | "recover";
  sleepScore: number;
  recoveryScore: number;
  loadScore: number;
  calibrating: boolean;
  /** Hours asleep the night before this day, or null when no sleep was recorded. */
  sleepHours: number | null;
  /** The latest HRV reading in the scorer's day window (the one the recovery score used), or null. */
  hrvMs: number | null;
  /** The day's latest resting heart rate, or null. */
  restingHrBpm: number | null;
  /** Total workout strain finished on this day; 0 when there was no workout. */
  strain: number;
}

export type HistoryDayInputs = Pick<ReadinessHistoryPoint, "sleepHours" | "hrvMs" | "restingHrBpm" | "strain">;

/**
 * What went into each day, for the History screen: the night before's sleep,
 * the latest HRV and resting heart rate the day's score used, and the strain of
 * workouts finished that local day (`tzOffsetMinutes` is local − UTC).
 */
export function historyDayInputs(
  dates: string[],
  sources: {
    sleep: SleepSample[];
    hrv: Array<{ startAt: Date; value: number | null }>;
    restingHr: Array<{ startAt: Date; value: number | null }>;
    workouts: Array<{ endAt: Date; strain: number }>;
  },
  tzOffsetMinutes = 0,
): Map<string, HistoryDayInputs> {
  return new Map(dates.map((iso) => {
    const window = sleepWindowForDate(dateStart(iso), tzOffsetMinutes);
    const slept = summarizeSleep(sources.sleep, window.start, window.end).durationHours;
    const dayStart = localDateStart(iso, tzOffsetMinutes);
    const dayEnd = addDays(dayStart, 1);
    // HRV and resting HR use the same day window as the scorer, so History shows
    // the reading the day's recovery score was built from.
    const scoredStart = dateStart(iso);
    const scoredEnd = addDays(scoredStart, 1);
    const hrv = latestInWindow(sources.hrv, scoredStart, scoredEnd);
    const restingHr = latestInWindow(sources.restingHr, scoredStart, scoredEnd);
    const strain = sources.workouts
      .filter((workout) => workout.endAt >= dayStart && workout.endAt < dayEnd)
      .reduce((total, workout) => total + workout.strain, 0);
    return [iso, {
      sleepHours: slept > 0 ? slept : null,
      hrvMs: hrv == null ? null : round(hrv, 1),
      restingHrBpm: restingHr == null ? null : round(restingHr, 1),
      strain: round(strain, 1),
    }];
  }));
}

/**
 * Rows saved before missing HRV was handled scored it as zero, which always left a "HRV 0ms" driver. That driver on a
 * day with no reading identifies those rows, so History can score them again.
 */
export function scoredMissingHrvAsZero(drivers: unknown): boolean {
  const recovery = (drivers as { recovery?: unknown } | null)?.recovery;
  return Array.isArray(recovery) && recovery.some((driver: { text?: unknown } | null) =>
    typeof driver?.text === "string" && driver.text.startsWith("HRV 0ms"));
}

const SCORES_AT_ONCE = 5;

/** Daily readiness scores over a window, backfilling any not-yet-computed days (no advisor/LLM). */
export async function getReadinessHistory(
  userId: string,
  days: number,
  requestedDate = defaultRequestedDate(),
  tzOffsetMinutes = 0,
): Promise<{ days: number; data: ReadinessHistoryPoint[] }> {
  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (user == null) throw new UserNotFoundError(userId);

  const target = dateStart(requestedDate);
  let startDate = addDays(target, -(days - 1));

  // Don't fabricate trend points for days before the user had any data.
  const [firstSample, firstWorkout] = await Promise.all([
    prisma.healthSample.findFirst({ where: { userId }, orderBy: { startAt: "asc" } }),
    prisma.workout.findFirst({ where: { userId }, orderBy: { startAt: "asc" } }),
  ]);
  const firstData = [firstSample?.startAt, firstWorkout?.startAt]
    .filter((value): value is Date => value != null)
    .sort((a, b) => a.getTime() - b.getTime())[0];
  if (firstData != null) {
    const firstDay = dateStart(firstData.toISOString().slice(0, 10));
    if (firstDay > startDate) startDate = firstDay;
  }

  const existing = await prisma.dailyScore.findMany({
    where: { userId, date: { gte: startDate, lte: target }, healthRevision: user.healthRevision },
  });

  const total = Math.floor((target.getTime() - startDate.getTime()) / DAY_MS) + 1;
  const dates = Array.from({ length: Math.max(total, 0) }, (_, index) =>
    addDays(startDate, index).toISOString().slice(0, 10));
  const inputs = await historyInputs(userId, dates, tzOffsetMinutes);
  const stored = new Map(existing
    .map((score) => [score.date.toISOString().slice(0, 10), score] as const)
    .filter(([iso, score]) => inputs.get(iso)?.hrvMs != null || !scoredMissingHrvAsZero(score.drivers)));

  // A pending night has no point of its own, even if a read with another time zone has already saved a score for it.
  const settled = dates.filter((iso) =>
    !nightIsPending(sleepWindowForDate(dateStart(iso), tzOffsetMinutes).end, inputs.get(iso)?.sleepHours ?? 0));
  // A first read can have a whole quarter to score, so days run a few at a time.
  const toScore = settled.filter((iso) => !stored.has(iso));
  const scored = new Map<string, Awaited<ReturnType<typeof computeScore>>>();
  for (let index = 0; index < toScore.length; index += SCORES_AT_ONCE) {
    await Promise.all(toScore.slice(index, index + SCORES_AT_ONCE).map(async (iso) => {
      scored.set(iso, await computeScore(userId, iso, tzOffsetMinutes));
    }));
  }

  const data: ReadinessHistoryPoint[] = [];
  for (const iso of settled) {
    const row = stored.get(iso);
    const dayInputs = inputs.get(iso) ?? { sleepHours: null, hrvMs: null, restingHrBpm: null, strain: 0 };
    if (row) {
      // The row may be from before a missing recovery reading ruled out Push. Only the call is capped: scoring the day
      // again would use this reader's time zone, which can count that night's sleep differently.
      const capped = row.decision === "push" && (dayInputs.hrvMs == null || dayInputs.restingHrBpm == null);
      data.push({
        ...dayInputs,
        date: iso,
        readiness: row.readiness,
        decision: capped ? "maintain" : row.decision as ReadinessHistoryPoint["decision"],
        sleepScore: row.sleepScore,
        recoveryScore: row.recoveryScore,
        loadScore: row.loadScore,
        calibrating: row.calibrating,
      });
    } else {
      const score = scored.get(iso);
      if (score?.date !== iso) continue;
      data.push({
        ...dayInputs,
        date: iso,
        readiness: score.readiness,
        decision: score.decision,
        sleepScore: score.pillars.sleep.score,
        recoveryScore: score.pillars.recovery.score,
        loadScore: score.pillars.load.score,
        calibrating: score.calibrating,
      });
    }
  }
  return { days, data };
}

/** Loads the samples behind `historyDayInputs` for a run of local days. */
async function historyInputs(
  userId: string,
  dates: string[],
  tzOffsetMinutes: number,
): Promise<Map<string, HistoryDayInputs>> {
  if (dates.length === 0) return new Map();
  const first = dates[0];
  const last = dates[dates.length - 1];
  const firstNight = sleepWindowForDate(dateStart(first), tzOffsetMinutes);
  const lastNight = sleepWindowForDate(dateStart(last), tzOffsetMinutes);
  const dayStart = localDateStart(first, tzOffsetMinutes);
  const dayEnd = addDays(localDateStart(last, tzOffsetMinutes), 1);
  const vitalsStart = dateStart(first);
  const vitalsEnd = addDays(dateStart(last), 1);
  const [sleep, vitals, workouts] = await Promise.all([
    prisma.healthSample.findMany({
      where: { userId, type: "sleep_analysis", startAt: { lt: lastNight.end }, endAt: { gt: firstNight.start } },
      select: { startAt: true, endAt: true, metadata: true },
      orderBy: { startAt: "asc" },
    }),
    prisma.healthSample.findMany({
      where: {
        userId,
        type: { in: ["hrv_sdnn", "resting_heart_rate"] },
        startAt: { gte: vitalsStart, lt: vitalsEnd },
        value: { not: null },
      },
      select: { type: true, startAt: true, value: true },
      // Same order as the scorer, so a tie picks the same reading.
      orderBy: [{ startAt: "asc" }, { hkUuid: "asc" }],
    }),
    prisma.workout.findMany({
      where: { userId, endAt: { gte: dayStart, lt: dayEnd } },
      select: { endAt: true, strain: true },
    }),
  ]);
  return historyDayInputs(dates, {
    sleep,
    hrv: vitals.filter((sample) => sample.type === "hrv_sdnn"),
    restingHr: vitals.filter((sample) => sample.type === "resting_heart_rate"),
    workouts,
  }, tzOffsetMinutes);
}

export async function getSleepDetails(userId: string, days: number, requestedDate = defaultRequestedDate(), tzOffsetMinutes = 0) {
  const target = dateStart(requestedDate);
  const start = addDays(target, -(days - 1));
  const samples = await prisma.healthSample.findMany({
    where: {
      userId,
      type: "sleep_analysis",
      startAt: { lt: addDays(target, 1) },
      endAt: { gt: addDays(start, -1) },
    },
    orderBy: { startAt: "asc" },
  });
  return {
    days,
    data: Array.from({ length: days }, (_, index) => {
      const day = addDays(start, index);
      const window = sleepWindowForDate(day, tzOffsetMinutes);
      return {
        date: day.toISOString().slice(0, 10),
        ...summarizeSleep(samples, window.start, window.end),
        ...sleepBounds(samples, window.start, window.end),
        stages: summarizeSleepStages(samples, window.start, window.end),
        timeline: sleepTimeline(samples, window.start, window.end),
      };
    }),
  };
}

export async function getTrainingDetails(
  userId: string,
  days: number,
  requestedDate = defaultRequestedDate(),
  tzOffsetMinutes = 0,
) {
  // The window has to close at the end of the caller's local day, not UTC's.
  // Anchoring it to UTC midnight dropped any workout that *ended* after
  // 00:00Z -- for a user at UTC-4 that is anything finished after 8pm, which
  // made an evening workout invisible until the next day.
  const end = addDays(localDateStart(requestedDate, tzOffsetMinutes), 1);
  const start = addDays(end, -days);
  const workouts = await prisma.workout.findMany({
    where: { userId, endAt: { gte: start, lt: end } },
    orderBy: { startAt: "desc" },
  });

  // Enrich each workout with max HR and HR-zone minutes computed from the raw
  // heart-rate samples already synced — no extra fields need to be uploaded.
  const earliest = workouts.reduce((min, workout) => (workout.startAt < min ? workout.startAt : min), end);
  const hrSamples = workouts.length === 0
    ? []
    : await prisma.healthSample.findMany({
        where: { userId, type: "heart_rate", startAt: { gte: earliest, lte: end }, value: { not: null } },
        select: { startAt: true, value: true },
        orderBy: { startAt: "asc" },
      });

  const HR_MAX = 190; // zone thresholds as % of an assumed max HR
  return {
    days,
    data: workouts.map((workout) => {
      const values = hrSamples
        .filter((sample) => sample.startAt >= workout.startAt && sample.startAt <= workout.endAt)
        .map((sample) => sample.value as number);
      const maxHrBpm = values.length > 0 ? Math.round(Math.max(...values)) : null;
      const zoneCounts = [0, 0, 0, 0, 0];
      for (const value of values) {
        const pct = value / HR_MAX;
        const zone = pct < 0.6 ? 0 : pct < 0.7 ? 1 : pct < 0.8 ? 2 : pct < 0.9 ? 3 : 4;
        zoneCounts[zone] += 1;
      }
      const hrZonesMin = values.length > 0
        ? zoneCounts.map((count) => round((count / values.length) * workout.durationMin, 1))
        : null;
      return {
        id: workout.id,
        sport: workout.sport,
        startAt: workout.startAt.toISOString(),
        endAt: workout.endAt.toISOString(),
        durationMin: workout.durationMin,
        avgHrBpm: workout.avgHrBpm,
        maxHrBpm,
        calories: workout.calories,
        strain: workout.strain,
        hrZonesMin,
      };
    }),
  };
}

export interface BodyDailyBucket {
  type: string;
  date: string;
  min: number;
  avg: number;
  max: number;
  /** The most-recent reading of the day — what Apple Health surfaces and what
   *  the recovery score keys off (see latestInWindow). The app's hero stat shows
   *  this, not `avg`: HRV swings widely intraday, so the mean is misleadingly low. */
  latest: number;
  count: number;
}

/**
 * Aggregate raw samples to one bucket per (type, local day). Buckets are keyed
 * on the user's local calendar day via `tzOffsetMinutes` (local − UTC; EDT =
 * −240) so an evening reading isn't filed under the next UTC day. `latest` is
 * chosen by timestamp and does not depend on input ordering.
 */
export function aggregateBodyDaily(
  samples: Array<{ type: string; startAt: Date; value: number | null }>,
  tzOffsetMinutes = 0,
): BodyDailyBucket[] {
  interface Bucket { sum: number; count: number; min: number; max: number; latest: number; latestAt: number; }
  const buckets = new Map<string, Bucket>();
  for (const sample of samples) {
    if (sample.value == null) continue;
    const dayIso = new Date(sample.startAt.getTime() + tzOffsetMinutes * 60_000).toISOString().slice(0, 10);
    const key = `${sample.type}|${dayIso}`;
    const at = sample.startAt.getTime();
    const bucket = buckets.get(key);
    if (bucket == null) {
      buckets.set(key, { sum: sample.value, count: 1, min: sample.value, max: sample.value, latest: sample.value, latestAt: at });
    } else {
      bucket.sum += sample.value;
      bucket.count += 1;
      bucket.min = Math.min(bucket.min, sample.value);
      bucket.max = Math.max(bucket.max, sample.value);
      if (at >= bucket.latestAt) { bucket.latest = sample.value; bucket.latestAt = at; }
    }
  }

  return Array.from(buckets.entries())
    .map(([key, bucket]) => {
      const [type, date] = key.split("|");
      return {
        type,
        date,
        min: round(bucket.min),
        avg: round(bucket.sum / bucket.count),
        max: round(bucket.max),
        latest: round(bucket.latest),
        count: bucket.count,
      };
    })
    .sort((a, b) => (a.type === b.type ? a.date.localeCompare(b.date) : a.type.localeCompare(b.type)));
}

export async function getBodyDetails(
  userId: string,
  days: number,
  requestedDate = defaultRequestedDate(),
  tzOffsetMinutes = 0,
) {
  // The requested day ends at the user's local midnight, not the server's UTC
  // midnight, so late-evening readings west of UTC aren't dropped from the window.
  const localEnd = dateStart(requestedDate).getTime() - tzOffsetMinutes * 60_000 + DAY_MS;
  const end = new Date(localEnd);
  const start = new Date(localEnd - days * DAY_MS);
  const samples = await prisma.healthSample.findMany({
    where: {
      userId,
      type: { in: ["hrv_sdnn", "resting_heart_rate", "heart_rate"] },
      startAt: { gte: start, lt: end },
    },
    orderBy: { startAt: "asc" },
  });
  // Aggregate to per-day buckets per type so the app charts trends without
  // shipping tens of thousands of raw heart-rate points.
  return { days, daily: aggregateBodyDaily(samples, tzOffsetMinutes) };
}
