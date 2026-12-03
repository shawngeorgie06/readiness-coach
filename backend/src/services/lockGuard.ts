import { APIConnectionError, APIError, noul, TypeSafeClient } from "@typesafe-ai/sdk";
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

/** Keyword fallback: the original check, kept for when Jev is unconfigured, unsure, or unreachable. */
export function regexViolatesLock(locked: Decision, advice: string): boolean {
  const text = advice.toLowerCase();
  if (locked === "recover") return /\b(pr|personal record|hard|push|max(?:imal)?|all.out|hiit|sprint)\b/.test(text);
  if (locked === "maintain") return /\b(pr|personal record|max(?:imal)?|all.out|hard session)\b/.test(text);
  return false;
}

/** A guard that asks Jev (a System One classifier, not an LLM) and falls back to the regex whenever Jev cannot answer clearly. */
export function createJevLockGuard(options: JevLockGuardOptions): LockGuard {
  let client: TypeSafeClient | undefined;
  let warned = false;

  // Errors that will recur on every request (bad key, bad config) are worth one line in the log;
  // transient ones are not, since the regex fallback already handles them.
  const warnOnce = (error: unknown) => {
    if (warned) return;
    const transient = error instanceof APIConnectionError || (error instanceof APIError && error.status >= 500);
    if (transient) return;
    warned = true;
    console.warn(`Jev lock guard disabled until restart: ${error instanceof Error ? error.message : String(error)}`);
  };

  return {
    async violatesLock(locked, advice) {
      if (locked === "push") return false;
      try {
        // Built lazily and inside the try: the constructor throws on a bad TYPESAFE_LOG_LEVEL.
        client ??= new TypeSafeClient({
          apiKey: options.apiKey,
          defaultModel: options.model ?? JEV_MODEL,
          // Per attempt, and retries add to it; keep the added latency on /coach/ask bounded.
          timeout: options.timeoutMs ?? 3_000,
          retry: { maxRetries: options.maxRetries ?? 0 },
          fetch: options.fetchFn,
        });
        const { answers } = await client.systemOne({
          state: { lockedDecision: locked, whatIsAllowedToday: ALLOWED_TODAY[locked], coachAdvice: advice },
          questions: { violates: VIOLATES_LOCK },
        });
        // Anything but a finite number (null, missing, a string) must not coerce to 0 and clear the lock.
        const yes: unknown = answers?.violates?.noul;
        if (typeof yes === "number" && Number.isFinite(yes)) {
          if (yes >= YES_THRESHOLD) return true;
          if (yes <= NO_THRESHOLD) return false;
        }
      } catch (error) {
        // Fall through: a classifier outage must never change the lock's behaviour.
        warnOnce(error);
      }
      return regexViolatesLock(locked, advice);
    },
  };
}

export const regexLockGuard: LockGuard = {
  violatesLock: async (locked, advice) => regexViolatesLock(locked, advice),
};

export function configuredLockGuard(): LockGuard {
  const apiKey = process.env.TYPESAFE_API_KEY?.trim();
  return apiKey ? createJevLockGuard({ apiKey }) : regexLockGuard;
}
