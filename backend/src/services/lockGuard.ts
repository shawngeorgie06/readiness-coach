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

// Near-maximal loads exceed both locks: 90-100%, alone or in a range. RPE is read separately, by `namesHighRpe`. On a maintain day a percentage is exempt
// only when it is explicitly a share of the usual training volume ("90% of your usual training load"); "95% of your
// usual top speed", "100% of your usual load" (the bar weight) and "95% of your estimated 1RM" still count. On a recover
// day any 90%+ figure counts, since no training is allowed.
const PERCENT = String.raw`(?:^|[^\d.])(?:9\d|100)(?:\.\d+)?\s?%`;
const USUAL_VOLUME = String.raw`\s*of\s+(?:your\s+|the\s+)?(?:(?:usual|normal|typical|regular|planned|weekly|daily)\s+)+(?:training\s+load|(?:training\s+)?(?:volume|mileage|distance|duration))\b`;
/** "Hard" already covers "as hard as you can" here; listing that too would let "don't go as hard as possible" clear it. */
const RECOVER_WORDS = String.raw`\b(?:empty(?:ing)? the tank|(?:everything|all) you(?:[’']ve got| have(?: got)?| can give)|prs?|personal records?|hard|push|near[\s-]maximum|(?:at|to|with|for) (?:a )?maximum (?:effort|intensity)|max(?:imal)?|all.out|hiit|sprints?|heavy|intervals?|tempo|threshold|races?|1rm|one.rep max|to failure|amrap|as many reps as)\b`;
const MAINTAIN_WORDS = String.raw`\b(?:as hard as (?:you|possible)|empty(?:ing)? the tank|(?:everything|all) you(?:[’']ve got| have(?: got)?| can give)|prs?|personal records?|near[\s-]maximum|(?:at|to|with|for) (?:a )?maximum (?:effort|intensity)|max(?:imal)?|1rm|one.rep max|all.out|hard sessions?|heavy|to failure|amrap|as many reps as)\b`;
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
  recover: new RegExp(`${PERCENT}|${RECOVER_WORDS}|${EXCEED_LIMIT}`, "g"),
  maintain: new RegExp(`${EXCEED_LIMIT}|${PERCENT}(?!${USUAL_VOLUME})|${MAINTAIN_WORDS}`, "g"),
};
const NEGATOR = /\b(?:no|not|don[’']t|never|avoid|skip|without|instead of|rather than|below|under|less than)\b/g;
const CLAUSE_BREAK = /[.;:!?,\n—–]|\s-\s/;
const NEGATED_VERBS = new Set(["do", "doing", "go", "going", "push", "pushing", "train", "training", "lift", "lifting", "run", "running", "try", "attempt", "too"]);
const ARTICLES = new Set(["a", "an", "the", "any"]);
/** Words that may follow a negated keyword in its clause ("skip heavy lifting today"). */
const NEGATED_TAIL = new Set(["work", "effort", "efforts", "session", "sessions", "set", "sets", "attempt", "attempts", "lifting", "training", "today", "tonight", "tomorrow", "entirely", "altogether", "completely"]);
/** Keywords that read as an instruction when they follow "and" ("skip intervals and sprint"), so a list never covers them. */
const VERB_FORMS = new Set(["sprint", "race", "push", "max", "hard", "pr", "empty the tank", "emptying the tank"]);
/**
 * "Under", "below" and "less than" set a ceiling. On maintain days only "below 90%" keeps the effort moderate;
 * on recover days any ceiling still describes training, so it never clears a keyword.
 */
const COMPARATIVE = /^(?:below|under|less than)$/;
const isLowCeiling = (keyword: string) => /^\D?90\s?%$/.test(keyword.trim());
/** How far a warning is read on each side of a keyword. With no break by then it is not taken as a warning, which also keeps very long advice quick to check. */
const MAX_CLAUSE = 300;
const TAIL_STOP = /\b(?:and|or|then)\b/;
const EXCEED_PHRASE = new RegExp(`^${EXCEED_LIMIT}$`);
const SENTENCE_END = /[.!?;\n]/;
/** "Avoid RPE 8, except on your last set": an exception right after the clause takes the warning back. */
const EXCEPTION_NEXT = /^[\s,:()—–-]*(?:except|excepting|excluding|unless|until|till|save for|save on|apart from|aside from|other than|outside of|barring|minus|but for|but not|only|with\s+(?:the\s+|an\s+|(?:one|1)\s+)?(?:sole\s+|single\s+|only\s+)?exceptions?)\b/;
const NUMBER_WORDS = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
/** An effort can be spelled out: "RPE nine", "RPE six to nine". */
const NUMBER_WORD = new RegExp(String.raw`\b(?:${NUMBER_WORDS.join("|")})\b`, "g");
const NUMBER = /(?<![\d.])\d+(?:,\d{3})*(?:\.\d+)?/g;
const TO = String.raw`\s*(?:[-‐‑–—−]|to|or|and)\s*`;
/** What may stand between "RPE" and its figure: "RPE: 8", "RPE ≥ 8", "RPE of about 8", "RPE should reach 8". */
const JOIN = String.raw`(?:[^\w,.!?]|\b(?:of|at|is|be|around|about|up|to|target|between|from|should|can|may|reach|hit)\b)*`;
const MEASURE = String.raw`(?:s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?|days?|weeks?|k|km|kilomet(?:er|re)s?|met(?:er|re)s?|mi|miles?)\b`;
const COUNTED = String.raw`(?:${MEASURE}|(?:am|pm|reps?|repetitions?|sets?|rounds?|times|laps?|steps?|breaths?|exercises?|singles|doubles|triples|strides?|squats?|lunges?|push-?ups?|pull-?ups?|curls?|kgs?|lbs?|pounds?|glasses|cups?|oz|ounces|lit(?:er|re)s?|bpm|points?|(?:each|per) (?:side|leg|arm|hand|foot))\b)`;
/** The figure belongs to "RPE" itself, alone or as the start of a range. */
const AFTER_RPE = new RegExp(String.raw`\brpe${JOIN}$`);
/** The second figure of a range: "RPE 6 to 8", "RPE between 6 and 8". */
const RANGE_AFTER_RPE = new RegExp(String.raw`\brpe${JOIN}\d+(?:\.\d+)?${TO}$`);
const IS_MEASURE = new RegExp(String.raw`^[\s-]?${MEASURE}`);
/** "8.5 RPE", "8/10 RPE", but not the reps in "3x8 RPE 6". */
const BEFORE_RPE = new RegExp(String.raw`^\+?(?:\s?/\s?10)?[\s-]{0,3}rpe\b(?!${JOIN}\d)`);
/** The 10 that ends the scale: "6/10", "6 out of 10", "1-10". */
const SCALE_END = /(?:\d\s?\/\s?|\b(?:out|\d) of |\b[01]\s?(?:[-–—]|to)\s?)$/;
/** Sets, reps and times: "3x8", "sets of 8", "7:10", "in bed by 10". */
const COUNT_BEFORE = /(?:(?:\d\s?[x×]\s?|\bsets? of )(?:\d+\s?(?:[-–—]|to|or)\s?)?|\d:|\b(?:bed|asleep|sleep) (?:by|before|at) )$/;
const COUNT_AFTER = new RegExp(
  String.raw`^\+?(?:${TO}\d+(?:\.\d+)?)?(?::\d|\s?%|\s?[x×]\s?\d|th\b|\s?(?:@|at)\s?rpe\s?\d|[\s-]?(?:(?:easy|light|moderate|total|working|controlled|slow|more)\s)?${COUNTED})`,
);
/** The figure is put on the effort scale by what follows it. */
const RATED_AFTER = /^\+?(?:\s?\/\s?10\b| (?:out )?of (?:a )?10\b|[\s-]?(?:level )?(?:effort|exertion|intensity|difficulty)\b| (?:on|in) (?:(?:an?|the|your) )?(?:(?:[^\s.!?;,]+ ){0,5}scale\b|rpe\b(?! ?\d)))/;
/** Seven itself is allowed, but not as a floor: "RPE > 7", "go above RPE 7", "at least RPE 7", "no lower than 7". */
const ABOVE = new RegExp(
  String.raw`(?:[>≥]\s?=?|\b(?:above|over|past|beyond|exceed(?:s|ed|ing)?|surpass(?:es|ed|ing)?|at least|at the least|minimum|min|floor|upwards?|north|up from|(?:more|higher|greater|harder|less|lower|easier) than|(?:\w+n[’']t|cannot|not|never|no|nothing|anything|avoid|without) (?:\w+ ){0,5}(?:below|under)))(?:[^\w.!?;]|\b(?:an?|the|your|of|is|at|around|about|rpe|effort|level)\b)*$`,
);
/**
 * "Less than 7" is a floor in "shouldn't feel easier than 7" and a ceiling in "keep RPE less than 7". There are too many
 * ways to say the first, so only a plain instruction made of these words is read as the second: "keep your effort from
 * dropping lower than 7" is a floor.
 */
const PLAIN_LESS =
  /[.!?;] (?:keep|hold|stay|train|work|lift|run)(?: (?:your|the|this|all|every|each|today|everything|it|things|at|to|an?|bit|little|slightly|well|much|top|main|last|final|working|rpe|effort|intensity|exertion|sets?|lifts?|work|session|run|ride)){0,4} (?:less|lower|easier) than (?:an? )?(?:rpe )?$/;
/** "7+", "7 or higher", "7 minimum". */
const OR_ABOVE = /^(?:\s?\/\s?10| out of 10)?(?:\s?\+|\s?-?\s?plus\b|,? (?:or|and) (?:higher|above|more|up|upwards?|over|harder|beyond|better)\b|,? (?:at (?:an? |the )?(?:least|minimum)|(?:as )?(?:a|the|your) (?:minimum|floor)|minimum|min\b|upwards?|up\b))/;
/**
 * The only ways "above 7" is read as a ceiling: "no higher than RPE 7", "don't go above 7", "don't let RPE rise above 7",
 * with nothing after it that could take it back ("until the last set").
 */
const CEILING_BEFORE = /\b(?:(?:no|not|nothing|never) (?:higher|harder|more|greater|above|over|past|beyond)(?: than)?|(?:don[’']t|do not|never|avoid|without) (?:(?:go|going|push|pushing|get|getting|work|working|train|training) |(?:let|letting) (?:your |the )?(?:rpe|effort|it) (?:go|rise|get|climb|creep|drift) )?(?:above|over|past|beyond|exceed|exceeding|higher than|harder than)) (?:an? )?(?:rpe )?(?:of )?$/;
const CEILING_AFTER = /^(?:\s?\/\s?10| out of 10)?(?: (?:today|tonight|at any point|on any (?:set|lift|exercise)))?\s?(?:[.!;,]|$)/;
/** The same ceilings with their figure, more rest or food rather than effort ("increase your rest between sets"), and measurements that are up ("your HRV is above baseline"), "don't add weight", "avoid anything harder", "don't let it climb" and "if it climbs, back off": none says to go higher. */
const NOT_A_RAISE = new RegExp(
  String.raw`${CEILING_BEFORE.source.slice(0, -1)}7(?![\d.]*\d)|\b(?:hrv|heart rate|pulse|readiness|recovery|score|sleep) (?:is|was|are|were|looks|sits|has been) (?:(?:a|bit|little|slightly|well|much|still|just|running|trending|way) )*(?:above|higher|over|past|up)\b|(?<!\b(?:no|not|never|\w+n[’']t|cannot|without|avoid)(?: (?:need|have|want))?(?: to)? )\b(?:don[’']t|do not|never|avoid|without|no need to) (?:add|increas|rais)(?:e|ing)? (?:(?:any|more|extra|the|your) )?(?:weights?|load|intensity|resistance|effort|pace)(?: (?:on|in|during|through|throughout|across|for) (?:(?:any|every|each) (?:sets?|lifts?|exercises?)|(?:the|your) (?:(?:last|final|working|top) (?:sets?|lifts?)|session|workout|run|ride)))?(?: (?:today|tonight))?(?=[.!;]|$)|(?<!\b(?:no|not|never|\w+n[’']t|cannot|without|avoid)(?: (?:need|have|want))?(?: to)? )\b(?:(?:avoid|skip|nothing|not|without) (?:anything )?|(?:no need to|don[’']t|do not|never|avoid) (?:go|going|push|pushing|work|working|train|training|lift|lifting) (?:any )?)(?:harder|heavier|tougher|higher|more (?:demanding|challenging|intense|difficult|aggressive))(?: (?:on|in|during|through|throughout|across|for) (?:(?:any|every|each) (?:sets?|lifts?|exercises?)|(?:the|your) (?:(?:last|final|working|top) (?:sets?|lifts?)|session|workout|run|ride)))?(?: (?:today|tonight|than that))?(?=[.!;]|$)|\b(?:don[’']t|do not|never|avoid|without) let(?:ting)? (?:(?:your|the) )?(?:rpe|effort|intensity|it) (?:rise|climb|creep|drift)(?: up)?(?: (?:on|in|during|through|throughout|across) (?:(?:any|every|each) (?:sets?|lifts?)|(?:the|your) (?:(?:last|final|working) (?:sets?|lifts?)|session|workout|run|ride)))?(?: (?:today|tonight))?(?=[.!;]|$)(?!\W{1,3}(?:(?:and|but|just|instead) )?sav(?:e|ing)\b)|\bbring(?:ing)? (?:the|your) (?:heart rate|hr|pulse) up(?: (?:gently|slowly|gradually|a little|a bit))?(?: with (?:an? )?(?:(?:easy|gentle|light|short|slow|brisk|\d+[ -]minutes?(?: of)?) ){1,2}(?:walk(?:ing)?|stroll|warm-?up|mobility(?: work)?|stretch(?:es|ing)?|spin|jog(?:ging)?|ride|row|bike(?: ride)?|cycling|pedal(?:ing|ling)?|movement))?(?=[.!;,]| before\b|$)|\btak(?:e|ing) the stairs up\b|\b(?:increas(?:e|ing)|rais(?:e|ing)|bump(?:ing)?(?: up)?|add(?:ing)?(?: (?:some|a (?:little|bit)))?) (?:(?:the|your|some|more|extra|of) ){0,2}(?:rest|recovery|sleep|water|fluids?|hydration|protein|carbs?|calories|mobility|stretching|breaks?|warm-?up|cool-?down)(?: (?:time|times|periods?|intake|work|length|duration|breaks?)){0,2}(?: (?:between|after|before) (?:(?:the|your|each|every|all) )?(?:sets?|exercises?|lifts?|rounds?|intervals?|sessions?|workouts?|training))?(?: (?:today|tonight|if needed|as needed|if you need(?: it| to)?))?(?=[.!;]|$|(?:,| and|, and|, then| and then) (?:keep|cool|stretch|stop|finish|stay|hold|walk|rest|breathe)\b| to (?:keep|hold|maintain|stay|recover|help|allow|let|avoid)\b| so\b)|\b(?:if|when|once) (?:(?:your|the) )?(?:rpe|effort|intensity|it) (?:(?:starts?|begins?) to )?(?:rise|climb|creep|drift)s?(?: up)?, (?:back off|slow down|ease (?:off|up|back)|stop|rest|walk|reduce|drop|lower|cut|end)(?: (?:and|the|your|a|little|bit|load|weight|pace|set|session|early|right|away|immediately|slow|down|rest|walk|stop|take|short|break|breather|pause|few|minutes?)){0,7}(?: until (?:it|you|your effort)(?:[’']re|[’']s| is| are)? (?:back|drops|falls|settles|comes|returns)(?: (?:back|down))? (?:at|to) (?:an? )?(?:rpe )?7(?=[.!;,]|$)(?!\.\d))?(?=[.!;]|$|, then (?:continue|resume|carry on|keep going)\b)|(?<=^|[.!?;,] |(?<!\b(?:no|not|never|\w+n[’']t|avoid|without|cannot)\b[^.!?;]{0,60})(?:7|,) and )(?:back off|slow down|ease (?:off|up|back)|stop|rest|walk|reduce|drop|lower|cut|end) (?:if|when|once) (?:(?:your|the) )?(?:rpe|effort|intensity|it) (?:(?:starts?|begins?) to )?(?:rise|climb|creep|drift)s?(?: up)?(?: or (?:your |the )?(?:form|technique|breathing) (?:slips|slides|fades|suffers|changes|breaks(?: down)?))?(?=[.!]|$)`,
  "g",
);
/** Any other talk of going higher takes the limit back, wherever it stands: "RPE 7 or slightly higher", "…, but go a little harder on the last set". */
const RAISE =
  /\b(?:higher|harder|heavier|tougher|above|beyond|exceed(?:s|ed|ing)?|surpass(?:es|ed|ing)?|increas(?:e|es|ing)|rais(?:e|es|ing)|bump|notch|upwards?|past(?! (?:few|week|day|night|month|couple|\d))|(?:go|goes|going|just|slightly|bit|little|touch|tad|hair|shade|smidge|fraction|or|and) over|(?:or|and|bit|little|touch|tad|slightly|some|even|give|do) more|add(?:ing)? (?:a (?:little|bit|touch)|some)\b(?! (?:of )?(?:(?:easy|light|gentle|extra) )?(?:mobility|stretch(?:es|ing)|walking|foam rolling|breathing|water|rest|sleep)(?:[.,;!?]|$| (?:work|after(?:wards?)?|before|at the end|tonight|today|between|to|and|or|for|if|when)\b))|add(?:ing)? (?:\w+ ){0,2}(?:weight|load|intensity|resistance|effort|lbs?|pounds?|kgs?|kilos?|points?)|(?:tak|bring|turn|kick|dial|crank)(?:e|s|es|ing)? (?:it|things|(?:(?:the|your) )?(?:effort|intensity|load|weight|rpe|pace)) up|(?:tak|bring|turn|kick|dial|crank)(?:e|s|es|ing)? (?:the|your|this|that|each|every) (?:(?!to |warm)\w+ ){1,3}up|(?:rpe|effort|intensity|exertion|load|weight|pace|(?:let|allow)(?:ting|ing)? (?:it|things)) (?:(?:to|can|should|will|may|is|keeps?|starts?|slowly|gradually|naturally|slightly|steadily) ){0,2}(?:ris(?:e|es|ing)|(?:climb|creep|drift)(?:s|ing)?)|(?:rising|climbing) (?:rpe|effort|intensity)|(?:another|an extra) gear|more (?:demanding|challenging|intense|difficult|aggressive(?:ly)?)|(?:mak(?:e|ing) (?:(?!not\b)\w+ ){0,3}(?:last|final|top|second|third|fourth|fifth|next|closing|working|heaviest|finisher|\d(?:nd|rd|th)) (?:(?!not\b)\w+ ){1,4}|(?:last|final|top|second|third|fourth|fifth|next|closing|working|heaviest|finisher|\d(?:nd|rd|th)) (?:\w+ ){0,3}(?:should|can|could|will|must|may|to) be (?:(?!not\b)\w+ ){1,2}|(?:finish|end)(?:ing)? (?:with|on) (?:the|your) )hardest(?!(?: \w+){0,3} at (?:an? )?(?:rpe )?[1-7]\b(?!\.\d))|(?:sav(?:e|ing)|leav(?:e|ing)|keep|hold|reserve|do) (?:that|it|this|those|something|some|one) (?:back )?(?:for|on|until|in) (?:the|your) (?:very )?(?:last|final|top) (?:\w+ )?(?:sets?|lifts?|reps?|rounds?|miles?|minutes?|intervals?)|up (?:the|your) (?:effort|intensity|load|weight|rpe|pace)|(?:an?|1|half a|another) (?:point|level|gear) up|up (?:an?|1|half a|another) (?:point|level|gear)|(?:go|step|mov|build|ramp|nudg|push|climb|creep|edg|drift|inch|tick)(?:e|s|es|ing)?(?: \w+){0,2} up(?! to))\b/;
/** Effort put in everyday words: "8 out of 10", "a 9/10 effort", "effort at an 8", "an 8 effort". */
const EFFORT_SCALE = new RegExp(
  String.raw`\brpe\b|\d\s?(?:\/|out of|of)\s?(?:a )?10\b(?! (?:nights?|days?|times|sessions?|weeks?|workouts?)\b)|\bscale\b|\b(?:effort|exertion|intensity|difficulty)\b[^.!?;]{0,40}\d|\d\+?[\s-]?(?:level )?(?:effort|exertion|intensity|difficulty)\b`,
);
/** "If your effort climbs, take a break, then resume at that same effort": "that same" is the higher one, unless the effort came back to 7 in between. */
const RESUME_HIGHER =
  /\b(?:ris(?:es?|ing)|climb(?:s|ing)?|creep(?:s|ing)?|drift(?:s|ing)?|spik(?:es?|ing)|jump(?:s|ing)?|surg(?:es?|ing)|shoots? up|(?:goes|gets|feels) (?:up|hard|tough))\b(?:(?!\b(?:back|returns?|returned|down|drops?|settles?) (?:\w+ ){0,3}7\b(?! ?(?:s|secs?|seconds?|m|mins?|minutes?)\b)).){1,400}\b(?:resum|continu)(?:e|ing) (?:at|with) that (?:same|higher|harder|faster|tougher)\b/;
const REACH = 60;

/**
 * True when advice that rates effort (RPE, or "out of 10") holds a figure over 7 that isn't plainly something else, such as reps or minutes.
 * The figure needn't touch "RPE", or be in the same sentence ("Warm up at RPE 6. Aim for an 8 on the final set"). A
 * warning counts too: the rest of the advice can take it back in too many ways to list ("avoid RPE 8-9. Aim for the
 * upper end on the last set"), and refusing costs only the fixed wording.
 */
function namesHighRpe(advice: string): boolean {
  const text = advice
    .replace(/(\d)\s?[¼½¾]/g, "$1.5")
    .normalize("NFKC")
    .toLowerCase()
    .replace(/(\d)\*(?=\d)/g, "$1x")
    .replace(/[*_`]/g, "")
    .replace(/\br\.\s?p\.\s?e\b\.?|\b(?:rat(?:e|ing) of )?perceived (?:exertion|effort)\b/g, "rpe")
    // "RPE8", "9RPE", "RPEs of 9".
    .replace(/\brpes?(?=\d|\b)/g, "rpe ")
    .replace(/(\d)rpes?\b/g, "$1 rpe ")
    // "7,5" with a decimal comma. Other endings could be a list: "RPE 6,8".
    .replace(/(?<![\d.,])(\d),(25|50?|75)(?![\d,])/g, "$1.$2")
    .replace(NUMBER_WORD, (word) => String(NUMBER_WORDS.indexOf(word)))
    .replace(/(\d) point (?=\d)/g, "$1.")
    .replace(/(\d)(?: and a half| 1\/2)\b/g, "$1.5")
    .replace(/\s+/g, " ");
  if (!EFFORT_SCALE.test(text)) return false;
  const raises = RAISE.test(text.replace(NOT_A_RAISE, " ")) || RESUME_HIGHER.test(text);
  return [...text.matchAll(NUMBER)].some((match) => {
    const value = Number(match[0].replaceAll(",", ""));
    const end = match.index + match[0].length;
    const before = text.slice(Math.max(0, match.index - REACH), match.index);
    const after = text.slice(end, end + REACH);
    // Where the note itself starts counts as the start of a sentence; where the reach was cut off doesn't.
    const sentence = match.index > REACH ? before : `. ${before}`;
    if (value < 7) return false;
    // "RPE 10.5" is off the scale but still says to go hard; "a low RPE 30 minute walk" doesn't.
    if (value > 10) return AFTER_RPE.test(before) && !COUNT_AFTER.test(after);
    if (value === 7) {
      const ceiling = CEILING_BEFORE.test(before) && CEILING_AFTER.test(after) && !EXCEPTION_NEXT.test(after.replace(CEILING_AFTER, ""));
      if (!OR_ABOVE.test(after) && (ceiling || PLAIN_LESS.test(sentence) || !ABOVE.test(before)) && !raises) return false;
    }
    if (value === 10 && SCALE_END.test(before)) return false;
    if (AFTER_RPE.test(before) || BEFORE_RPE.test(after)) return true;
    // "3x5 - 9/10 effort", "three sets of 6 to 8 out of 10": an effort, though it follows a count.
    if (RATED_AFTER.test(after)) return true;
    // In "RPE 5 – 10 minutes" the second number is a length of time, not effort.
    if (RANGE_AFTER_RPE.test(before)) return !IS_MEASURE.test(after);
    return !COUNT_BEFORE.test(before) && !COUNT_AFTER.test(after);
  });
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
 *   "less than") only covers 90% on maintain days, since "below 95%" still allows
 *   near-maximal work and any training breaks a recover day;
 * - the words between them fit "negator [verb] [verb] [article] [keyword and|or]* keyword", so the negator governs
 *   it ("skip heavy lifting", "don't go too hard", "avoid intervals and sprints"), not something else
 *   ("skip warmups and sprint", "do not stop at RPE 9", "avoid intervals and go hard");
 * - a keyword reached through a list is not a verb form or a cap phrase ("skip the intervals and sprint" and
 *   "avoid PRs and exceed that cap" count);
 * - the rest of its clause, up to "and", "or" or "then", holds only other keywords or words like "work" or "today"
 *   ("don't push hard today"), so "don't go too hard on your 30-minute run" and "skip the AMRAP and PR today
 *   instead" still count;
 * - no exception follows the clause ("avoid heavy lifting, unless you feel good");
 * - a cap phrase is negated directly, and the rest of its sentence is empty, words like "today", or one scope with no
 *   exception ("don't exceed that limit during the last set"), so "until the last set", "…, but go past it" and
 *   "during warmups and then add more" count. A warning naming two scopes counts too; doubt errs toward the lock.
 */
function isNegated(locked: "recover" | "maintain", text: string, match: RegExpExecArray, keyword: RegExp): boolean {
  const end = match.index + match[0].length;
  const before = text.slice(Math.max(0, match.index - MAX_CLAUSE), match.index).split(CLAUSE_BREAK);
  const after = text.slice(end, end + MAX_CLAUSE).split(CLAUSE_BREAK);
  if (before.length === 1 && match.index > MAX_CLAUSE) return false;
  if (after.length === 1 && text.length > end + MAX_CLAUSE) return false;
  const clause = before[before.length - 1];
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
  const clauseRest = after[0];
  if (EXCEPTION_NEXT.test(text.slice(end + clauseRest.length))) return false;
  const tail = clauseRest.split(TAIL_STOP)[0];
  const tailWords = tail.trim().split(/\s+/).filter(Boolean);
  if (EXCEED_PHRASE.test(match[0].trim())) {
    const sentence = text.slice(end, end + MAX_CLAUSE).split(SENTENCE_END);
    if (sentence.length === 1 && text.length > end + MAX_CLAUSE) return false;
    return governed && list.length === 0 && capHolds(sentence[0].trim());
  }
  if (!governed || (list.length > 0 && VERB_FORMS.has(match[0].trim()))) return false;
  return tailWords.every((word) => NEGATED_TAIL.has(word) || keyword.test(word));
}

/**
 * Keyword fallback: the original check, kept for when Jev is unconfigured, unsure, or unreachable.
 * It is a heuristic and cannot catch every phrasing; Jev is the primary check when configured.
 * A keyword counts only when it is not negated in its own clause, so warnings like "skip heavy lifting" pass.
 * An RPE figure over 7 is the exception: it counts even in a warning (`namesHighRpe`).
 */
export function regexViolatesLock(locked: Decision, advice: string): boolean {
  if (locked === "push") return false;
  if (namesHighRpe(advice)) return true;
  // "To technical failure" is still "to failure".
  const text = advice.toLowerCase().replace(/\bto (?:the point of|technical|muscular|muscle|form|complete|total|absolute|full|near) failure\b/g, "to failure");
  const keyword = new RegExp(LOCK_PATTERNS[locked].source);
  for (const match of text.matchAll(LOCK_PATTERNS[locked])) {
    if (!isNegated(locked, text, match, keyword)) return true;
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
