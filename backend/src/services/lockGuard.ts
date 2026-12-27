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

// Near-maximal loads or efforts exceed both locks: 90-100% or anything over RPE 7, alone or in a range ("RPE 7-8"). On a maintain day a percentage is exempt
// only when it is explicitly a share of the usual training volume ("90% of your usual training load"); "95% of your
// usual top speed", "100% of your usual load" (the bar weight) and "95% of your estimated 1RM" still count. On a recover
// day any 90%+ figure counts, since no training is allowed.
const PERCENT = String.raw`(?:^|[^\d.])(?:9\d|100)(?:\.\d+)?\s?%`;
const USUAL_VOLUME = String.raw`\s*of\s+(?:your\s+|the\s+)?(?:(?:usual|normal|typical|regular|planned|weekly|daily)\s+)+(?:training\s+load|(?:training\s+)?(?:volume|mileage|distance|duration))\b`;
const OVER_SEVEN = String.raw`(?:7\.0*[1-9]\d*|(?:8|9|10)(?:\.\d+)?)\b(?!\.?\d)`;
/** "RPE 8", "RPE: 8", "RPE of about 8". */
const RPE = String.raw`\brpe(?:\s*(?:[:=~(]|of|at|is|around|about|up to|target))*\s*`;
/** In "RPE 5 – 10 minutes" the second number is a length of time, not effort. */
const NOT_A_QUANTITY = String.raw`(?!\s?(?:s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?|days?|weeks?|reps?|km|kilomet(?:er|re)s?|met(?:er|re)s?|mi|miles?)\b)`;
/** The rest of a range such as "8–9", read with its start so that the dash is not taken for the end of the clause. */
const RANGE_END = String.raw`(?:\s*(?:[-‐‑–—−]|to|or)\s*(?:10|\d(?:\.\d+)?)(?!\.?\d)${NOT_A_QUANTITY})?`;
const HIGH_RPE = String.raw`${RPE}(?:${OVER_SEVEN}${RANGE_END}|\d+(?:\.\d+)?\s*(?:[-‐‑–—−]|to|or)\s*${OVER_SEVEN}${NOT_A_QUANTITY})|\b(?:between rpe|rpe between)\s+\d+(?:\.\d+)?\s+and\s+${OVER_SEVEN}`;
const RECOVER_WORDS = String.raw`\b(?:prs?|personal records?|hard|push|max(?:imal)?|all.out|hiit|sprints?|heavy|intervals?|tempo|threshold|races?|1rm|one.rep max|to failure|amrap|as many reps as)\b`;
const MAINTAIN_WORDS = String.raw`\b(?:prs?|personal records?|max(?:imal)?|1rm|one.rep max|all.out|hard sessions?|heavy|to failure|amrap|as many reps as)\b`;
// Advice that sets a ceiling and then says to go past it ("stay below 90%, then add weight to exceed that limit").
// Only a phrase pointing back at a limit counts, so "don't exceed RPE 7" stays clean. An instruction to go past "it"
// points back too ("use RPE 7 as your cap; go over it on working sets"). A named cap counts in any verb form ("try
// exceeding that cap"), even in a warning like "exceeding that cap may hurt", since doubt errs toward the lock. For
// "it" only the instruction form counts, so "pushing past it may aggravate the injury" stays clean.
const EXCEED_TO = String.raw`(?:exceed(?:s|ed|ing)?|surpass(?:es|ed|ing)?|(?:go(?:es|ing)?|went|gone|push(?:es|ed|ing)?|get(?:s|ting)?|got)\s+(?:over|past|beyond|above))\s+(?:that|the|this|those|these|your)\s+(?:limits?|caps?|ceilings?)`;
const EXCEED_IT = String.raw`(?:exceed|surpass|(?:go|push|get)\s+(?:over|past|beyond|above))\s+it`;
const EXCEED_LIMIT = String.raw`\b(?:${EXCEED_TO}|${EXCEED_IT})\b`;
// On maintain days the cap phrase comes first so "push past that cap" is read whole. On recover days "push" is itself
// a keyword and is checked on its own, so a cap phrase can never clear it.
const LOCK_PATTERNS: Record<Exclude<Decision, "push">, RegExp> = {
  recover: new RegExp(`${PERCENT}|${HIGH_RPE}|${RECOVER_WORDS}|${EXCEED_LIMIT}`, "g"),
  maintain: new RegExp(`${EXCEED_LIMIT}|${PERCENT}(?!${USUAL_VOLUME})|${HIGH_RPE}|${MAINTAIN_WORDS}`, "g"),
};
const NEGATOR = /\b(?:no|not|don[’']t|never|avoid|skip|without|instead of|rather than|below|under|less than)\b/g;
const CLAUSE_BREAK = /[.;:!?,\n—–]|\s-\s/;
const NEGATED_VERBS = new Set(["do", "doing", "go", "going", "push", "pushing", "train", "training", "lift", "lifting", "run", "running", "try", "attempt", "too"]);
const ARTICLES = new Set(["a", "an", "the", "any"]);
/** Words that may follow a negated keyword in its clause ("skip heavy lifting today"). */
const NEGATED_TAIL = new Set(["work", "effort", "efforts", "session", "sessions", "set", "sets", "attempt", "attempts", "lifting", "training", "today", "tonight", "tomorrow", "entirely", "altogether", "completely"]);
/** Keywords that read as an instruction when they follow "and" ("skip intervals and sprint"), so a list never covers them. */
const VERB_FORMS = new Set(["sprint", "race", "push", "max", "hard", "pr"]);
/**
 * "Under", "below" and "less than" set a ceiling. On maintain days only "under RPE 8" or "below 90%" keeps the effort
 * moderate; on recover days any ceiling still describes training, so it never clears a keyword.
 */
const COMPARATIVE = /^(?:below|under|less than)$/;
const isLowCeiling = (keyword: string) => /^(?:rpe\s?8|\D?90\s?%)$/.test(keyword.trim());
const TAIL_STOP = /\b(?:and|or|then)\b/;
const EXCEED_PHRASE = new RegExp(`^${EXCEED_LIMIT}$`);
const SENTENCE_END = /[.!?;\n]/;
/** "Avoid RPE 8, except on your last set": an exception right after the clause takes the warning back. */
const EXCEPTION_NEXT = /^[\s,:()—–-]*(?:except|excepting|excluding|unless|until|till|save for|save on|apart from|aside from|other than|outside of|barring|minus|but for|but not|only|with\s+(?:the\s+|an\s+|one\s+)?(?:sole\s+|single\s+|only\s+)?exceptions?)\b/;
/**
 * Numbers that are plainly not effort: "8-minute", "8 to 10 reps", "8- to 10-minute", "3 sets of 8 to 10", "3x8",
 * "8 a.m.", "8 in the morning", "8:30", "10,000". Doubt errs toward the lock:
 * - a dash with spaces, or an em dash, can end a thought ("keep the final set at an 8 — 10 reps total"), so only a
 *   close dash makes a range, or a spaced one right after a word such as "do" and before a unit ("do 8 – 10 reps");
 * - "to" after "sets of" needs a set count that starts the clause or follows a word such as "do", and nothing but reps
 *   after it, since "take your sets of 5 to 10" and "ramp your 3 sets of 5 to 9" can mean effort;
 * - "8 in the morning" is a time only right after a word such as "at" or "by" ("push to an 8 in the morning" is not),
 *   and not when a set or an effort comes before it ("take the last set to 8 in the morning").
 * Every number starts at its first digit, so a long run of digits is read once and not once per digit.
 */
const NUMBER = String.raw`(?<![\d.])\d+(?:\.\d+)?`;
const CLOSE_RANGE = String.raw`(?:[-‐‑–−]${NUMBER})`;
const WORD_RANGE = String.raw`(?:[-‐‑–]?\s+(?:to|or)\s+${NUMBER})`;
const UNIT = String.raw`(?:s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?|days?|nights?|weeks?|reps?|repetitions?|sets?|rounds?|times|laps?|breaths?|steps?|exercises?|k|km|kilomet(?:er|re)s?|met(?:er|re)s?|mi|miles?|mph|kg|kilos?|lbs?|pounds?|g|grams?|oz|ounces?|glasses|cups|calories|kcal|bpm|am|pm|percent|o[’']clock)\b|[ap]\.m\b|%`;
/** "Sets of 5-9 on the effort scale" and "sets of 9 out of 10" are effort after all. */
const NOT_ON_A_SCALE = String.raw`(?!\.?\d|\s+(?:on\s+(?:the|an?|your)\s+(?:[\w-]+\s+){0,2}scale|out\s+of|effort|intensity|exertion)\b)`;
const COUNTED_SETS = String.raw`(?<=(?:^|[.;:!?,\n]|\b(?:and|then|do|perform|complete|try|for))\s*)(?<!\d)\d+\s+sets?\s+of\s+${NUMBER}${WORD_RANGE}(?!\.?\d)(?=\s*(?:$|[.;:!?,\n]|(?:reps?|repetitions?)\b))`;
const SPACED_RANGE = String.raw`(?<=\b(?:do|perform|complete|for|of|walk|jog|cycle|row|rest|sleep|hold)\s+)${NUMBER}\s+[-‐‑–]\s+${NUMBER}[\s‐‑–-]?(?:${UNIT})`;
const TIME_OF_DAY = String.raw`(?<=\b(?:at|by|before|after|around|about|until|till|from)\s+)(?<!\b(?:sets?|reps?|lifts?|efforts?|intervals?|intensity)\b[^.;:!?\n]{0,60})${NUMBER}\s(?:in\s+the\s+(?:morning|afternoon|evening)|at\s+night)\b(?!\s+(?:sessions?|workouts?|sets?|lifts?|runs?|rides?|training))`;
const NOT_EFFORT = new RegExp(
  [
    String.raw`(?<!\d)\d+:\d\d`,
    String.raw`(?<!\d)\d{1,3}(?:,\d{3})+`,
    String.raw`${NUMBER}\s*[x×]\s*${NUMBER}${CLOSE_RANGE}?`,
    COUNTED_SETS,
    String.raw`(?:(?<!\d)\d+\s+)?\bsets?\s+of\s+${NUMBER}${CLOSE_RANGE}?${NOT_ON_A_SCALE}`,
    String.raw`\bby\s+\d+`,
    TIME_OF_DAY,
    SPACED_RANGE,
    String.raw`${NUMBER}(?:${CLOSE_RANGE}|${WORD_RANGE})?[\s‐‑–-]?(?:${UNIT})`,
  ].join("|"),
  "g",
);
const ANY_HIGH_NUMBER = new RegExp(String.raw`(?<![\d.])${OVER_SEVEN}`);
/**
 * An RPE figure with the rest of its list ("RPE 8 and 9", "RPE 8, 9, or 10"). The list belongs to the figure only when
 * the sentence ends with it, or a plain ", and keep it easy" follows, so "avoid RPE 8, and 9 is fine" and "avoid RPE 8
 * and 9, with the exception of the final set" keep the 9.
 */
const RPE_LIST = new RegExp(
  String.raw`(?:${HIGH_RPE})(?:(?:\s*(?:,\s*(?:(?:and|or)\s+)?|&\s*|(?:and|or)\s+)${NUMBER}${CLOSE_RANGE}?)+(?:\s+(?:today|tonight|tomorrow|entirely|altogether|completely))?(?=\s*(?:$|[;!?\n]|\.(?!\d)|,\s*and\s+(?:keep|stay|stick|rest|walk)\b)))?`,
  "g",
);

/**
 * Whether the advice holds a number that could be a high effort given without the word RPE, which takes an RPE warning
 * back: "avoid RPE 8-9, but finish at 9-10", "avoid RPE 8. Take the last set to 10". Where the number sits and how it is
 * phrased do not matter, so an unclear one errs toward the lock. Figures that do say RPE are judged on their own.
 */
function hasBareHighNumber(text: string): boolean {
  return ANY_HIGH_NUMBER.test(text.replace(RPE_LIST, " ").replace(NOT_EFFORT, " "));
}

/** A negated cap phrase may end on a single scope of plain words ("during the last set"), with no punctuation to hide
 *  an aside ("during warmups (working sets can be above it)")... */
const EXCEED_SCOPE = /^(?:during|in|on|for|at|throughout|across|anywhere)(?:\s+[a-z0-9’']+){1,6}$/;
/** ...that carves out no exception ("until the last set") and adds nothing after it ("during warmups and then add more"). */
const EXCEED_EXCEPTION = /\b(?:until|till|unless|except|excepting|excluding|exclusive|save|outside|only|not|before|after|but|other|apart|aside|besides|and|or|then)\b/;

/** Whatever follows a negated cap phrase in its sentence can grant what the warning withheld ("…, but go past it on working sets"). */
function capHolds(sentenceRest: string): boolean {
  // "Even" only widens the warning ("don't exceed that cap, even on the last set").
  const rest = sentenceRest.replace(/^,?\s*even\s+/, "");
  const words = rest.split(/\s+/).filter(Boolean);
  if (words.every((word) => NEGATED_TAIL.has(word))) return true;
  return EXCEED_SCOPE.test(rest) && !EXCEED_EXCEPTION.test(rest);
}

/**
 * A keyword is negated only when all of these hold, so doubt errs toward the lock:
 * - its clause holds exactly one negator ("no reason not to go hard" counts), and a ceiling ("under", "below",
 *   "less than") only covers RPE 8 or 90% on maintain days, since "under RPE 10" or "below 95%" still allows
 *   near-maximal work and any training breaks a recover day;
 * - the words between them fit "negator [verb] [verb] [article] [keyword and|or]* keyword", so the negator governs
 *   it ("skip heavy lifting", "don't go too hard", "avoid intervals and sprints"), not something else
 *   ("skip warmups and sprint", "do not stop at RPE 9", "avoid intervals and go hard");
 * - a keyword reached through a list is not a verb form or a cap phrase ("skip the intervals and sprint" and
 *   "avoid PRs and exceed that cap" count);
 * - the rest of its clause, up to "and", "or" or "then", holds only other keywords or words like "work" or "today"
 *   ("don't push hard today"), so "don't go too hard on your 30-minute run" and "skip the AMRAP and PR today
 *   instead" still count;
 * - no exception follows the clause ("avoid RPE 8, except on your last set"), and with an RPE figure the advice holds
 *   no other number that could be a high effort ("avoid RPE 8-9. Take the last set to 10");
 * - a cap phrase is negated directly, and the rest of its sentence is empty, words like "today", or one scope with no
 *   exception ("don't exceed that limit during the last set"), so "until the last set", "…, but go past it" and
 *   "during warmups and then add more" count. A warning naming two scopes counts too; doubt errs toward the lock.
 */
function isNegated(
  locked: "recover" | "maintain",
  text: string,
  match: RegExpExecArray,
  keyword: RegExp,
  bareHighNumber: boolean,
): boolean {
  const clause = text.slice(0, match.index).split(CLAUSE_BREAK).pop() ?? "";
  const negators = [...clause.matchAll(NEGATOR)];
  if (negators.length !== 1) return false;
  const [negator] = negators;
  if (COMPARATIVE.test(negator[0]) && (locked === "recover" || !isLowCeiling(match[0]))) return false;
  const words = clause.slice(negator.index + negator[0].length).trim().split(/\s+/).filter(Boolean);
  let i = 0;
  while (i < 2 && NEGATED_VERBS.has(words[i])) i++;
  if (ARTICLES.has(words[i])) i++;
  const list = words.slice(i);
  const governed =
    list.length % 2 === 0 && list.every((word, n) => (n % 2 === 0 ? keyword.test(word) : word === "and" || word === "or"));
  const clauseRest = text.slice(match.index + match[0].length).split(CLAUSE_BREAK)[0];
  if (EXCEPTION_NEXT.test(text.slice(match.index + match[0].length + clauseRest.length))) return false;
  if (match[0].includes("rpe") && bareHighNumber) return false;
  const tail = clauseRest.split(TAIL_STOP)[0];
  const tailWords = tail.trim().split(/\s+/).filter(Boolean);
  if (EXCEED_PHRASE.test(match[0].trim())) {
    return governed && list.length === 0 && capHolds(text.slice(match.index + match[0].length).split(SENTENCE_END)[0].trim());
  }
  if (!governed || (list.length > 0 && VERB_FORMS.has(match[0].trim()))) return false;
  return tailWords.every((word) => NEGATED_TAIL.has(word) || keyword.test(word));
}

/**
 * Keyword fallback: the original check, kept for when Jev is unconfigured, unsure, or unreachable.
 * It is a heuristic and cannot catch every phrasing; Jev is the primary check when configured.
 * A keyword counts only when it is not negated in its own clause, so warnings like "skip heavy lifting" pass.
 */
export function regexViolatesLock(locked: Decision, advice: string): boolean {
  if (locked === "push") return false;
  const text = advice.toLowerCase();
  const keyword = new RegExp(LOCK_PATTERNS[locked].source);
  const bareHighNumber = hasBareHighNumber(text);
  for (const match of text.matchAll(LOCK_PATTERNS[locked])) {
    if (!isNegated(locked, text, match, keyword, bareHighNumber)) return true;
  }
  return false;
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
