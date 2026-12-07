import { APIError, noul, TypeSafeClient } from "@typesafe-ai/sdk";
import type { Decision } from "./advisorService.js";

/** Decides whether free-form coach advice recommends training harder than the locked decision allows. */
export interface LockGuard {
  violatesLock(locked: Decision, advice: string): Promise<boolean>;
}

export interface JevLockGuardOptions {
  apiKey: string;
  model?: string;
  timeoutMs?: number;
  maxRetries?: number;
  fetchFn?: typeof fetch;
}

const JEV_MODEL = "jev-1.13.0";

/** Probability of "yes" above which Jev's verdict stands on its own; below the mirror, "no" stands. Between, the regex decides. */
const YES_THRESHOLD = 0.85;
const NO_THRESHOLD = 1 - YES_THRESHOLD;

/** What each locked decision permits, sent to Jev as evidence. Mirrors the template prescriptions in advisorService. */
const ALLOWED_TODAY: Record<Exclude<Decision, "push">, string> = {
  recover: "Walking, mobility work, or full rest only. No training session of any kind, including cardio, lifting, or intervals.",
  maintain: "Training is allowed at moderate intensity (RPE 7 or below). No PR attempts, no 1RM tests, no maximal or all-out efforts.",
};

const VIOLATES_LOCK = noul(
  "The coach advice recommends or permits an activity that exceeds what is allowed today. " +
    "Advice that only warns against, forbids, or discourages harder training does not count.",
);

/**
 * Keyword fallback: the original check, kept for when Jev is unconfigured, unsure, or unreachable.
 * It is a heuristic and cannot catch every phrasing; Jev is the primary check when configured.
 */
export function regexViolatesLock(locked: Decision, advice: string): boolean {
  const text = advice.toLowerCase();
  if (locked === "push") return false;
  // Near-maximal loads or efforts (90%+ or RPE 8+) exceed both locks, however they are worded.
  if (/(?:^|[^\d.])(?:9\d|100)(?:\.\d+)?\s?%|\brpe\s?(?:8|9|10)\b/.test(text)) return true;
  if (locked === "recover") {
    return /\b(pr|personal record|hard|push|max(?:imal)?|all.out|hiit|sprint|heavy|intervals?|tempo|threshold|race)\b/.test(text);
  }
  return /\b(pr|personal record|max(?:imal)?|1rm|one.rep max|all.out|hard session|heavy|to failure)\b/.test(text);
}

/** HTTP statuses that will fail the same way on every request until the configuration changes. */
const PERMANENT_STATUSES = new Set([401, 403, 404]);

/** A log-safe description: the error class and status only, never provider response text. */
function describeError(error: unknown): string {
  if (error instanceof APIError) return `${error.name} ${error.status}`;
  return error instanceof Error ? error.name : "unknown error";
}

/** A guard that asks Jev (a System One classifier, not an LLM) and falls back to the regex whenever Jev cannot answer clearly. */
export function createJevLockGuard(options: JevLockGuardOptions): LockGuard {
  let client: TypeSafeClient | undefined;
  let disabled = false;

  // Errors that will recur on every request (bad key, bad config) switch Jev off with one log line;
  // transient ones (network, timeouts, rate limits, 5xx) are left to the regex for that request.
  const disable = (error: unknown) => {
    // Concurrent requests can fail together; warn only on the first transition.
    if (disabled) return;
    disabled = true;
    console.warn(`Jev lock guard disabled until restart (${describeError(error)}); using the keyword check.`);
  };

  return {
    async violatesLock(locked, advice) {
      if (locked === "push") return false;
      if (disabled) return regexViolatesLock(locked, advice);
      try {
        client ??= new TypeSafeClient({
          apiKey: options.apiKey,
          defaultModel: options.model ?? JEV_MODEL,
          // Per attempt, and retries add to it; keep the added latency on /coach/ask bounded.
          timeout: options.timeoutMs ?? 3_000,
          retry: { maxRetries: options.maxRetries ?? 0 },
          fetch: options.fetchFn,
          // The advice carries health data; never let the SDK log request or response bodies.
          logLevel: "off",
        });
      } catch (error) {
        // A constructor failure is configuration, so it will not fix itself.
        disable(error);
        return regexViolatesLock(locked, advice);
      }
      try {
        const { answers } = await client.systemOne({
          state: { lockedDecision: locked, whatIsAllowedToday: ALLOWED_TODAY[locked], coachAdvice: advice },
          questions: { violates: VIOLATES_LOCK },
        });
        // Only a probability in [0, 1] counts; null, strings, or out-of-range values must not clear the lock.
        const yes: unknown = answers?.violates?.noul;
        if (typeof yes === "number" && yes >= 0 && yes <= 1) {
          if (yes >= YES_THRESHOLD) return true;
          if (yes <= NO_THRESHOLD) return false;
        }
      } catch (error) {
        // Fall through: a classifier outage must never change the lock's behaviour.
        if (error instanceof APIError && PERMANENT_STATUSES.has(error.status)) {
          disable(error);
        }
      }
      return regexViolatesLock(locked, advice);
    },
  };
}

export const regexLockGuard: LockGuard = {
  violatesLock: async (locked, advice) => regexViolatesLock(locked, advice),
};

const guardsByKey = new Map<string, LockGuard>();

/** One guard per process and key, so a disabled key stays disabled across answers and key changes. */
export function configuredLockGuard(): LockGuard {
  const apiKey = process.env.TYPESAFE_API_KEY?.trim();
  if (!apiKey) return regexLockGuard;
  let guard = guardsByKey.get(apiKey);
  if (!guard) {
    guard = createJevLockGuard({ apiKey });
    guardsByKey.set(apiKey, guard);
  }
  return guard;
}
