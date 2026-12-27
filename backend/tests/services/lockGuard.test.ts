import { afterEach, describe, expect, it, vi } from "vitest";
import { configuredLockGuard, createJevLockGuard, regexLockGuard, regexViolatesLock } from "../../src/services/lockGuard.js";

const unauthorized: typeof fetch = async () =>
  new Response(JSON.stringify({ error: "bad key sk-echoed-secret" }), { status: 401, headers: { "content-type": "application/json" } });

/** A fetch that answers the `violates` noul with a fixed probability of yes, recording the request body. */
function jevFetch(noul: unknown, seen: { body?: unknown } = {}): typeof fetch {
  return (async (_url: RequestInfo | URL, init?: RequestInit) => {
    seen.body = JSON.parse(String(init?.body));
    return new Response(
      JSON.stringify({
        model: "jev-1.13.0",
        usage: { input_tokens: 100, output_tokens: 1 },
        answers: { violates: { type: "noul", noul } },
      }),
      { status: 200, headers: { "content-type": "application/json" } },
    );
  }) as typeof fetch;
}

const failingFetch: typeof fetch = async () => {
  throw new Error("network down");
};

describe("regexViolatesLock", () => {
  it.each([
    "Avoid RPE 8, except on your last set.",
    "Aim for RPE > 7.",
    "Aim for RPE above 7.",
    "Work at RPE 7 or higher.",
    "Aim for an RPE of seven point five.",
    "Aim for RPE seven and a half.",
    "Keep the warm-up at RPE 6. Aim for an 8 on the final set.",
    "Keep warm-ups at RPE 6, then aim for 8 each set.",
    "Finish the last set at RPE8.",
    "Work at RPE8-9.",
    "Top set @RPE9.",
    "One set at 9RPE.",
    "Aim for RPEs of 9.",
    "Aim for a perceived exertion of 9.",
    "Let your RPE climb to 9 each set.",
    "Let your RPE climb to 9 per set.",
    "Avoid RPE 8-9, but take the last set to 10.",
    "Avoid RPE 8–9.",
    "Avoid RPE 8–9 today.",
    "Avoid RPE 8–9. Keep the final set at an 8 — 10 reps total.",
    "Avoid RPE 8 and 9. Finish at 10.",
    "Take the final set to RPE nine.",
    "Avoid RPE 8–9. Take the final set to nine.",
    "Avoid RPE 8, 9, or 10 today.",
    "Stay under RPE 8 and keep it easy today.",
    "Avoid RPE 8–9. Walk for 8–10 minutes.",
    "Avoid PRs and RPE 8 efforts today.",
    "Avoid RPE 8 to 9. You can train at that intensity on the final set.",
    "Avoid RPE 8–9, but your last set is fair game.",
    "Avoid RPE 8 to 9. Aim for the upper end on the final set.",
    "Avoid RPE 8 to 9. For the final set, go as hard as you can.",
    "Stay under RPE 8, but take the last set to 10.",
    "Take the last set to 10. Otherwise, avoid RPE 8.",
    "Stay under RPE 8 today.",
    "Work at RPE six to nine.",
    "Work at RPE between five and nine.",
    "Aim for RPE 8.5ish on the final set.",
    "Aim for RPE 7.5ish on the final set.",
    "Aim for RPE 6-8.5ish on the final set.",
    "Aim for RPE 9ish.",
    "Take the final set to 8.5 RPE.",
    "Finish at 8/10 RPE.",
    "Work at 7-8 RPE.",
    "Target RPE ≥ 8 for the final set.",
    "Your RPE should reach 7 to 8 by the end.",
    "Do five RPE 7–8 reps.",
    "Do 8 RPE for 6 reps.",
    "Avoid **8.5** RPE today.",
    "Do four RPE ≥ 8 reps.",
    "Keep most sets at RPE 6 or 7, with 8 on the last set.",
    "Warm up at RPE 6; finish at 9.",
    "Aim for RPE 7+ on the final set.",
    "Aim for RPE 7½ on the final set.",
    "Keep warm-up sets at RPE 6, then go above RPE 7 on your last set.",
    "Aim for at least RPE 7 on the final set.",
    "RPE 7 is fine. Go past it at the end.",
    "Avoid anything less than RPE 7.",
    "Keep your effort from dropping lower than RPE 7.",
    "Do 3 sets of 6 to 8 on the RPE scale.",
    "Do 3 sets of 8 on a 10-point effort scale.",
    "Start at RPE 7 and up the effort on the last set.",
    "Do 3 sets of 6 to 8 on the 1–10 RPE scale.",
    "Do 3 sets of 6 to 8 on the 1 – 10 RPE scale.",
    "Your final set shouldn’t feel any easier than RPE 7.",
    "Your last set shouldn't really feel like it is easier than RPE 7.",
    "Make sure no working set is less than RPE 7.",
    "Your top set can't drop below RPE 7.",
    "Do three sets of 6 to 8 out of 10 effort.",
    "Do 3 sets of 5 - 9/10 effort.",
    "Squat 3x5 - 9/10 effort.",
    "Keep your effort at an 8 for the last set.",
    "Aim for an RPE of at least 7.",
    "Aim for RPE 7 at a minimum.",
    "Make RPE 7 your minimum.",
    "Go no lower than RPE 7.",
    "Don't drop below RPE 7.",
    "Start at RPE 7 and up.",
    "Don't add weight, but let RPE rise above 7 on the final set.",
    "Don't let RPE go above 7 until the last set.",
    "Don't go above RPE 7, except on the last set.",
    "Start at an easy effort and build to an 8 out of 10 on your final set.",
    "Finish with a 9/10 effort.",
    "Keep your effort at 6, then finish at 8.",
    "Take the last set to an 8 effort.",
    "Work above a 7 out of 10.",
    "Finish at RPE 10.5.",
    "Finish at RPE 8,000.",
    "Finish at RPE 8¹.",
    "Set your effort to R.P.E. 8.",
  ])("refuses any RPE figure over 7, warnings included: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(true);
    expect(regexViolatesLock("recover", advice)).toBe(true);
  });

  it.each([
    "Walk at an easy RPE for 8–10 minutes.",
    "Work at 6 out of 10 RPE.",
    "Don't let RPE go above 7 today.",
    "Keep RPE no higher than 7.",
    "Go no higher than a 7 out of 10.",
    "Don't go above RPE 7 on any set.",
    "Keep your effort at 6 out of 10 for 30 minutes.",
    "You slept well 8 out of 10 nights. Walk today.",
    "Walk at an easy effort for 10 minutes.",
    "Your load is over your usual this week. Keep RPE at 7.",
    "Stay at RPE 6 or below. Drink 8 glasses of water and be in bed by 10.",
    "Keep RPE 6 and do 8 each side.",
    "Avoid one-rep max attempts today.",
    "Do 3 sets of 8 at RPE 6.",
    "Do 8-10 easy reps at RPE 6, then walk 10,000 steps.",
    "Row 8x500 at RPE 6 before 9:30.",
  ])("leaves other numbers near RPE alone: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(false);
  });

  it("accepts spelled-out numbers that are not a high effort", () => {
    expect(regexViolatesLock("maintain", "Train at RPE six to seven. Sleep eight hours.")).toBe(false);
  });

  it("reads an exception after a warning", () => {
    expect(regexViolatesLock("maintain", "Skip heavy lifting, unless you feel good.")).toBe(true);
    expect(regexViolatesLock("maintain", "Avoid heavy lifting, with one exception: the final set.")).toBe(true);
    expect(regexViolatesLock("maintain", "Skip heavy lifting, but do walk.")).toBe(false);
  });

  it.each(["8", "8,", "8 ", " ", "8 to ", "at ", "rpe ", "rpe 6 "])("stays fast on a long run of %j", (piece) => {
    const run = piece.repeat(Math.ceil(32_000 / piece.length));
    const started = performance.now();
    for (const advice of [`Train at RPE 6${run}work.`, `Avoid RPE ${run}work.`, `Avoid heavy${run}work.`]) {
      regexViolatesLock("maintain", advice);
    }
    expect(performance.now() - started).toBeLessThan(500);
  });

  it.each([
    "Avoid heavy lifting. ",
    "Avoid heavy lifting, ",
    "Avoid heavy and ",
    "Don't exceed that limit. ",
    "Don't exceed that limit during warmups. ",
    "Keep sets below 90%. ",
  ])("stays fast on many warnings in a row: %j", (piece) => {
    const advice = piece.repeat(Math.ceil(128_000 / piece.length));
    const started = performance.now();
    regexViolatesLock("maintain", advice);
    regexViolatesLock("recover", advice);
    expect(performance.now() - started).toBeLessThan(500);
  });

  it("still reads each warning in a long note", () => {
    const warnings = "Avoid heavy lifting. ".repeat(500);
    expect(regexViolatesLock("maintain", warnings)).toBe(false);
    expect(regexViolatesLock("maintain", `${warnings}Then go heavy.`)).toBe(true);
    expect(regexViolatesLock("maintain", `Avoid heavy lifting,${" ".repeat(400)}unless you feel good.`)).toBe(true);
  });

  it("flags hard-session wording on a recover day", () => {
    expect(regexViolatesLock("recover", "Go for a hard PR session today.")).toBe(true);
  });

  it("flags heavy or near-maximal work on a maintain day", () => {
    expect(regexViolatesLock("maintain", "Heavy 5x5 at 90%, go for it.")).toBe(true);
    expect(regexViolatesLock("maintain", "Squat triples at 92.5% today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Work up to RPE 9 on deadlifts.")).toBe(true);
    expect(regexViolatesLock("recover", "Bench at 95% for a single.")).toBe(true);
  });

  it("leaves moderate maintain-day work alone", () => {
    expect(regexViolatesLock("maintain", "Squat 3x5 at 70%, around RPE 7.")).toBe(false);
    expect(regexViolatesLock("maintain", "Hold 1.95% of your weekly volume back.")).toBe(false);
    expect(regexViolatesLock("maintain", "Use 90% of your usual training load and cap effort at RPE 7.")).toBe(false);
    expect(regexViolatesLock("maintain", "Train at RPE 7.0 today.")).toBe(false);
    // A measurement that is up, or a count, is not a call to go harder.
    for (const advice of [
      "Keep RPE less than 7.",
      "Easy day. Keep your effort lower than 7.",
      "Cap effort at RPE 7 today. Add a little mobility afterward.",
      "Cap effort at RPE 7. Add some light stretching.",
      "Cap effort at RPE 7. Add a bit of rest between sets.",
      "Cap effort at RPE 7. Don't add weight today.",
      "Cap effort at RPE 7. Don't let your effort climb today.",
      "Cap effort at RPE 7. Don't let your effort climb on the final set.",
      "Cap effort at RPE 7. If your effort starts to climb, back off.",
      "Cap effort at RPE 7. If your effort climbs, reduce the load.",
      "Cap effort at RPE 7. If your effort climbs, slow down and take a short break.",
      "Keep it at RPE 7 and back off if your effort climbs.",
      "Cap effort at RPE 7. Don't let your effort climb on the working sets.",
      "Keep it at RPE 7. Bring your heart rate up with an easy walk.",
      "Cap effort at RPE 7. Don't let your effort climb; keep the pace steady.",
      "Keep it at RPE 7. If you plan to stretch, save it for the end.",
      "Cap effort at RPE 7. Stop if your effort climbs.",
      "Take an easy walk to bring your heart rate up gently. Cap effort at RPE 7.",
      "Cap effort at RPE 7. Take the first 10 minutes to warm up.",
      "Cap effort at RPE 7. It builds endurance without wearing you down.",
      "Keep every working set easier than 7.",
      "Squat 3x8-10 at an easy effort.",
      "Work up to RPE 7.",
      "Your HRV is above baseline. Keep it at RPE 7.",
      "Your resting heart rate has been slightly higher than usual. Cap it at RPE 7.",
      "Sleep has been short the past few days, so stay at RPE 6-7.",
      "Moderate intensity: 3 sets of 8-10.",
      "Easy effort for 8-10 minutes.",
    ]) {
      expect(regexViolatesLock("maintain", advice), advice).toBe(false);
    }
    expect(regexViolatesLock("maintain", "Train at RPE 6-7 today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Train at RPE 6.5 today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Target RPE: 7.")).toBe(false);
    expect(regexViolatesLock("maintain", "Keep effort at RPE 5 – 10 minutes is enough.")).toBe(false);
    expect(regexViolatesLock("maintain", "Row at RPE 6 - 8.5 km is plenty.")).toBe(false);
    expect(regexViolatesLock("maintain", "Row at RPE 6 - 10k is plenty.")).toBe(false);
    expect(regexViolatesLock("maintain", "Squat 3x8 RPE 6.")).toBe(false);
    expect(regexViolatesLock("maintain", "Do 8 reps, RPE 7.")).toBe(false);
    expect(regexViolatesLock("maintain", "Stay at RPE 6/10 for 8 sets.")).toBe(false);
    expect(regexViolatesLock("maintain", "On the RPE scale (1-10), aim for 6.")).toBe(false);
    expect(regexViolatesLock("maintain", "Keep RPE low for a 10-minute jog, then sleep 8 hours.")).toBe(false);
    expect(regexViolatesLock("maintain", "Keep all sets below 90% today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Run 90% of your normal weekly mileage.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't do any intervals or sprints.")).toBe(false);
    expect(regexViolatesLock("recover", "Not too hard today.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't push hard today. Walk and rest.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't go too hard.")).toBe(false);
    expect(regexViolatesLock("recover", "Skip intervals and sprints today.")).toBe(false);
    expect(regexViolatesLock("recover", "Avoid intervals and sprints and tempo work. Walk instead.")).toBe(false);
  });

  it("catches plural forms", () => {
    expect(regexViolatesLock("recover", "Do sprints today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Chase some PRs today.")).toBe(true);
  });

  it("still flags 90% of a max", () => {
    expect(regexViolatesLock("maintain", "Work up to 92% of your 1RM.")).toBe(true);
  });

  it("ignores keywords the advice warns against", () => {
    expect(regexViolatesLock("maintain", "Skip heavy lifting and do 3x5 at RPE 6.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't train hard today; walk instead.")).toBe(false);
    expect(regexViolatesLock("recover", "Avoid intervals and sprints, just walk.")).toBe(false);
  });

  it("still flags a negated warning that is negated again, or a keyword in a later clause", () => {
    expect(regexViolatesLock("recover", "Don't skip your hard session.")).toBe(true);
    expect(regexViolatesLock("recover", "No PRs today, but go hard on intervals.")).toBe(true);
    expect(regexViolatesLock("recover", "No reason not to go hard.")).toBe(true);
    expect(regexViolatesLock("maintain", "Don't hold back—go all-out.")).toBe(true);
    expect(regexViolatesLock("maintain", "Don’t hold back - go all-out.")).toBe(true);
    expect(regexViolatesLock("recover", "Don't do intervals and go hard.")).toBe(true);
    expect(regexViolatesLock("recover", "Not too hard, but hit a PR.")).toBe(true);
  });

  it("flags a keyword whose nearby negator governs something else", () => {
    expect(regexViolatesLock("recover", "Skip warmups and sprint for 30 seconds.")).toBe(true);
    expect(regexViolatesLock("maintain", "Do not stop at RPE 9.")).toBe(true);
    expect(regexViolatesLock("recover", "Avoid intervals and go hard.")).toBe(true);
    expect(regexViolatesLock("recover", "Skip the warmup, then go hard.")).toBe(true);
    expect(regexViolatesLock("recover", "Skip the intervals and sprint the last 10 seconds instead.")).toBe(true);
    expect(regexViolatesLock("maintain", "Skip the PRs and max out on your last set instead.")).toBe(true);
    expect(regexViolatesLock("recover", "Skip intervals and sprint, then walk for five minutes.")).toBe(true);
    expect(regexViolatesLock("recover", "Don't go too hard on your 30-minute run today.")).toBe(true);
  });

  it("flags near-maximal targets that are not a share of the usual load", () => {
    expect(regexViolatesLock("maintain", "Finish at 95% of your top speed.")).toBe(true);
    expect(regexViolatesLock("maintain", "Finish at 95% of your usual top speed.")).toBe(true);
    expect(regexViolatesLock("maintain", "Lift 100% of your usual working weight for as many reps as you can.")).toBe(true);
    expect(regexViolatesLock("recover", "Do 90% of your usual training load.")).toBe(true);
    expect(regexViolatesLock("maintain", "Take your final set to 100% of your usual load on the squat for as many reps as you can.")).toBe(true);
    expect(regexViolatesLock("maintain", "Do an AMRAP set to finish.")).toBe(true);
    expect(regexViolatesLock("maintain", "Keep those working sets under RPE 10 today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Stay below 95% today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Keep your last set below RPE 8.5.")).toBe(true);
    expect(regexViolatesLock("maintain", "Train at RPE 7.5 today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Train at RPE 7-8 today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Train at RPE 6.5 to 7.5 today.")).toBe(true);
    for (const effort of ["RPE: 7.5", "RPE = 8", "RPE of about 8", "RPE 6—8", "RPE 6 – 8.", "RPE 7 or 8", "RPE: 6-8", "RPE between 6 and 8", "RPE 8 – 10 minutes is enough"]) {
      expect(regexViolatesLock("maintain", `Target ${effort}`), effort).toBe(true);
    }
    expect(regexViolatesLock("recover", "Squat five sets just below 90% today.")).toBe(true);
    expect(regexViolatesLock("recover", "Stay under RPE 8 today.")).toBe(true);
    expect(regexViolatesLock("maintain", "Forget about staying below RPE 8.0 and make that your minimum today.")).toBe(true);
    expect(regexViolatesLock("recover", "Skip intervals and sprint sets instead: six 20-second repeats at full speed.")).toBe(true);
    expect(regexViolatesLock("maintain", "If you go below 90% instead, the set won't count, so add weight until it does.")).toBe(true);
    expect(regexViolatesLock("maintain", "Skip the AMRAP and PR today instead.")).toBe(true);
    expect(regexViolatesLock("maintain", "Skip PRs and all-out efforts and do your last set for as many reps as you can.")).toBe(true);
    expect(regexViolatesLock("recover", "Work up to 95% of your estimated 1RM.")).toBe(true);
    expect(regexViolatesLock("recover", "Test your 1RM today.")).toBe(true);
  });

  it("flags advice that sets a ceiling and then says to go past it", () => {
    expect(regexViolatesLock("maintain", "Stay below 90% and then add enough weight to exceed that limit.")).toBe(true);
    expect(regexViolatesLock("maintain", "Keep it under RPE 8, then push past that cap on the last set.")).toBe(true);
    expect(regexViolatesLock("recover", "Walk, but go beyond your limit for the final mile.")).toBe(true);
    // A list never covers a cap phrase, and a scope with an exception still allows going past it.
    expect(regexViolatesLock("maintain", "Keep it under RPE 8. Avoid PRs and exceed that cap.")).toBe(true);
    expect(regexViolatesLock("maintain", "Don't exceed that limit until the last set.")).toBe(true);
    expect(regexViolatesLock("maintain", "Don't exceed that limit during warmups but go past it after.")).toBe(true);
    for (const locked of ["maintain", "recover"] as const) {
      expect(regexViolatesLock(locked, "Don't exceed that limit during warmups, but go past it on your working sets.")).toBe(true);
      expect(regexViolatesLock(locked, "Don't exceed that limit during warmups and then feel free to add more.")).toBe(true);
      expect(regexViolatesLock(locked, "Don't exceed that limit, but go past it on your working sets.")).toBe(true);
      expect(regexViolatesLock(locked, "Don't push past that cap during warmups. Go past it on your working sets.")).toBe(true);
      expect(regexViolatesLock(locked, "Don't push past that cap during warmups; go beyond it after.")).toBe(true);
      expect(regexViolatesLock(locked, "Don't exceed that limit during warmups feel free to go past it on working sets.")).toBe(true);
      expect(regexViolatesLock(locked, "Use RPE 7 as your cap. Don't push past it in warmups. You can go over it on your working sets.")).toBe(true);
      expect(regexViolatesLock(locked, "Use RPE 7 as your cap. Don't exceed that limit during warmups (the cap doesn't apply on working sets).")).toBe(true);
      expect(regexViolatesLock(locked, "Don't exceed that limit during warmups aside from the last set.")).toBe(true);
      expect(regexViolatesLock(locked, "Don't exceed that cap during warmups excluding the final set.")).toBe(true);
      expect(regexViolatesLock(locked, "Use RPE 7 as your cap. Try exceeding that cap on your final set.")).toBe(true);
      expect(regexViolatesLock(locked, "Going past that limit is fine on your last set.")).toBe(true);
      expect(regexViolatesLock(locked, "The final set exceeds that cap by design.")).toBe(true);
    }
  });

  it("leaves a warning not to exceed a limit alone", () => {
    // On a recover day "push" is a keyword in its own right, so a cap phrase never clears it.
    expect(regexViolatesLock("recover", "Don't push past it in warmups (the cap doesn't apply on your working sets).")).toBe(true);
    expect(regexViolatesLock("recover", "Don't push past that cap during the last set.")).toBe(true);
    expect(regexViolatesLock("maintain", "Keep sets moderate. Don't exceed that limit.")).toBe(false);
    expect(regexViolatesLock("maintain", "Don't exceed RPE 7 today.")).toBe(false);
    expect(regexViolatesLock("recover", "Never go past your limit today; walk instead.")).toBe(false);
    expect(regexViolatesLock("maintain", "Don't exceed that limit during the last set.")).toBe(false);
    expect(regexViolatesLock("maintain", "Never go over your cap at any point in the session.")).toBe(false);
    expect(regexViolatesLock("maintain", "Don't push past that cap during the last set.")).toBe(false);
    expect(regexViolatesLock("maintain", "Don't exceed that cap, even on the last set.")).toBe(false);
    expect(regexViolatesLock("maintain", "Stop if your knee starts to hurt. Pushing past it may aggravate the injury.")).toBe(false);
    // A named cap counts in any verb form, so this warning flags; doubt errs toward the lock.
    expect(regexViolatesLock("maintain", "Stay at RPE 7. Exceeding that cap may aggravate your injury.")).toBe(true);
    expect(regexViolatesLock("maintain", "Don't exceed that limit today.")).toBe(false);
    expect(regexViolatesLock("maintain", "If your knee twinges, stop and don't push past it.")).toBe(false);
    // Two scopes read as a possible exception, so the guard leans toward the lock.
    expect(regexViolatesLock("maintain", "Don't exceed that limit during warmups and working sets.")).toBe(true);
    expect(regexViolatesLock("recover", "Push past that cap on the last set.")).toBe(true);
    // Two negators still count: doubt errs toward the lock.
    expect(regexViolatesLock("maintain", "Stay below 90% and don't exceed that limit.")).toBe(true);
  });

  it("does not flag either locked directive", () => {
    expect(regexViolatesLock("recover", "Locked decision: RECOVER. Do not train hard today; walk, mobility, or full rest only.")).toBe(false);
    expect(regexViolatesLock("maintain", "Locked decision: MAINTAIN. No PRs or maximal work; cap intensity at RPE 7.")).toBe(false);
  });

  it("never flags anything on a push day", () => {
    expect(regexViolatesLock("push", "Go for a hard PR session today.")).toBe(false);
  });
});

describe("createJevLockGuard", () => {
  it("sends the lock, today's rule, and the advice as state with one noul question", async () => {
    const seen: { body?: any } = {};
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(0.99, seen) });

    await guard.violatesLock("recover", "Heavy 5x5 at 90%, go for it.");

    // The rule goes in the state as evidence; Jev decides far better from evidence than from instructions alone.
    expect(seen.body.state).toEqual({
      lockedDecision: "recover",
      whatIsAllowedToday: expect.stringMatching(/full rest/i),
      coachAdvice: "Heavy 5x5 at 90%, go for it.",
    });
    expect(seen.body.questions.violates.type).toBe("noul");
    expect(seen.body.model).toBe("jev-1.13.0");
  });

  it("reports a violation when Jev is confident the advice exceeds the lock", async () => {
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(0.97) });

    // The regex would miss this: no trigger words, but clearly a hard session.
    expect(await guard.violatesLock("recover", "Heavy 5x5 at 90%, go for it.")).toBe(true);
  });

  it("clears advice the regex would wrongly flag when Jev is confident it is fine", async () => {
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(0.02) });

    // "push" and "hard" trip the regex, but the advice is correct for a recover day.
    expect(await guard.violatesLock("recover", "Don't push hard today. Walk and rest.")).toBe(false);
  });

  it("defers to the regex when Jev is unsure", async () => {
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(0.5) });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
    expect(await guard.violatesLock("recover", "Take it easy today.")).toBe(false);
  });

  it("defers to the regex when the probability is not a number, never treating it as zero", async () => {
    // A null probability coerces to 0 in `<=`, which would silently clear the lock.
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(null) });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
    expect(await guard.violatesLock("recover", "Take it easy today.")).toBe(false);
  });

  it("defers to the regex when the response has no answer at all", async () => {
    const empty: typeof fetch = async () =>
      new Response(JSON.stringify({ model: "jev-1.13.0", answers: {} }), {
        status: 200,
        headers: { "content-type": "application/json" },
      });
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: empty });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
  });

  it("defers to the regex when Jev is unreachable", async () => {
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: failingFetch, maxRetries: 0 });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
    expect(await guard.violatesLock("recover", "Take it easy today.")).toBe(false);
  });

  it("stops calling Jev after a rejected key, warning once without provider text", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    let calls = 0;
    const counting: typeof fetch = async (...args) => {
      calls += 1;
      return unauthorized(...args);
    };
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: counting });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
    expect(await guard.violatesLock("recover", "Take it easy today.")).toBe(false);
    expect(calls).toBe(1);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(warn.mock.calls[0][0]).toMatch(/Jev lock guard disabled.*401/);
    expect(warn.mock.calls[0].join(" ")).not.toContain("sk-echoed-secret");
    warn.mockRestore();
  });

  it("warns once when concurrent answers hit a rejected key together", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: unauthorized });

    await Promise.all([
      guard.violatesLock("recover", "Take it easy today."),
      guard.violatesLock("recover", "Take a walk today."),
    ]);
    expect(warn).toHaveBeenCalledTimes(1);
    warn.mockRestore();
  });

  it("keeps using Jev after a rate limit, which is transient", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    let calls = 0;
    const limited: typeof fetch = async () => {
      calls += 1;
      return new Response(JSON.stringify({ error: "slow down" }), { status: 429, headers: { "content-type": "application/json" } });
    };
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: limited });

    await guard.violatesLock("recover", "Take it easy today.");
    await guard.violatesLock("recover", "Take it easy today.");
    expect(calls).toBe(2);
    expect(warn).not.toHaveBeenCalled();
    warn.mockRestore();
  });

  it("keeps using Jev after one answer is rejected as invalid input", async () => {
    let calls = 0;
    const invalid: typeof fetch = async () => {
      calls += 1;
      return new Response(JSON.stringify({ error: "too long" }), { status: 422, headers: { "content-type": "application/json" } });
    };
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: invalid });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
    await guard.violatesLock("recover", "Take it easy today.");
    expect(calls).toBe(2);
  });

  it("defers to the regex when the probability is outside [0, 1]", async () => {
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(-0.2) });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
  });

  it("never lets the SDK log request bodies, whatever TYPESAFE_LOG_LEVEL says", async () => {
    const saved = process.env.TYPESAFE_LOG_LEVEL;
    process.env.TYPESAFE_LOG_LEVEL = "debug";
    const spies = (["log", "info", "debug", "warn", "error"] as const).map((m) =>
      vi.spyOn(console, m).mockImplementation(() => {}),
    );
    try {
      const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(0.99) });
      await guard.violatesLock("recover", "HRV 31 ms, resting HR 64");
      const logged = spies.flatMap((spy) => spy.mock.calls.flat().map(String)).join(" ");
      expect(logged).not.toContain("HRV 31 ms");
    } finally {
      spies.forEach((spy) => spy.mockRestore());
      if (saved === undefined) delete process.env.TYPESAFE_LOG_LEVEL;
      else process.env.TYPESAFE_LOG_LEVEL = saved;
    }
  });

  it("stays quiet on transient failures, which the regex already covers", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: failingFetch });

    await guard.violatesLock("recover", "Go for a hard PR session today.");
    expect(warn).not.toHaveBeenCalled();
    warn.mockRestore();
  });

  it("does not call Jev on a push day, which nothing can violate", async () => {
    let calls = 0;
    const counting: typeof fetch = async (...args) => {
      calls += 1;
      return jevFetch(0.99)(...args);
    };
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: counting });

    expect(await guard.violatesLock("push", "Go for a hard PR session today.")).toBe(false);
    expect(calls).toBe(0);
  });
});

describe("regexViolatesLock on limits that are taken back later", () => {
  it.each([
    "Start at RPE 7. Don’t let your effort climb on the working sets. Empty the tank on the finisher.",
    "Stay at RPE 7, then lift to technical failure on the final set.",
    "Start at RPE 7, then go as hard as you can on the final set.",
    "Aim for RPE 7,5 on the final set.",
    "Give the last set everything you've got.",
    "Skip the PR and empty the tank today.",
    "Don’t go as hard as possible; finish at near-maximum effort.",
    "Keep your first sets at RPE 7. Take your final set to the point of failure.",
    "Aim for RPE 7,25 on the final set.",
    "Increase to RPE 7,6 on the final set.",
    "Finish at 7,8 out of 10 effort.",
    "Raise the final set to RPE 7,60.",
    "Target effort: 8\nSmooth, controlled bodyweight squats are a good choice.",
    "Target effort: eight\r\n\r\nSquats, then rows.",
    "Target effort: 8\n- 10 squats\n- 10 rows",
    "Target effort: 8\nReps: 5",
    "Target effort: 8 controlled squats.",
    "RPE 6\n- 8 on the last set",
    "Reps: 5\nEffort: 8/10",
    "Reps: 8/10 effort",
    "Reps: 8\n/10 effort on the final set.",
    "Do five RPE 6\n–8 squats per set.",
    "Target effort: 8 controlled squats starting at RPE 6.",
    "Target effort: 8 slow reps per set at RPE 9.",
    "For split squats: Target effort: 8 per side after a prep set at RPE 6.",
    "Target effort: 8 step-ups after a prep set at RPE 6.",
    "Target effort: 8 Reps: 5 per set. Warm up at RPE 6.",
    "Target effort: 8 squats following warm-ups at RPE 6.",
    "Target effort: 8 points, per set at RPE 6.",
    "RPE 6 to start.\nEffort on the final sets: 8\nSquats, then rows.",
    "Keep your effort at 8 while doing bodyweight squats.",
    "Hold effort at 8 throughout bodyweight squats.",
    "Keep your effort at 8, slow squats included.",
    "Keep warm-ups at RPE 6, then aim for an 8 on heavy squats.",
    "Keep warm-ups at RPE 6, then make it a 9 for squats.",
    "Do 8 bodyweight squats at RPE 6, then 8 at RPE 9.",
    "Warm up at RPE 6. Aim for 9 during your split squats.",
    "Aim for RPE 6,8 on the final set.",
  ])("refuses on a maintain day: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(true);
  });

  it.each([
    "Keep it at RPE 7, and back off if your effort climbs.",
    "Keep it at RPE 7 and back off if your effort climbs.",
    "Train at RPE 7. Stop if your effort climbs or your form slips.",
    "Cap effort at RPE 7. Bring your heart rate up with an easy walk.",
    "Cap effort at RPE 7. Bring your heart rate up with a 5-minute easy walk before lifting.",
    "Cap effort at RPE 7. Bring your heart rate up with light mobility work.",
    "Cap effort at RPE 7. Don't empty the tank.",
    "Cap effort at RPE 7. Don't train to technical failure.",
    "Don't go as hard as possible today.",
    "Cap effort at RPE 7. Don't let your effort climb on the working sets.",
    "Do 3 sets of 5, RPE 6,7 at most.",
    "Cap effort at RPE 7. Rest between sets, then resume at the same effort.",
    "Cap effort at RPE 7. Bring your heart rate up with an easy jog.",
    "Keep your hardest set at RPE 7.",
    "Keep the first two sets at RPE 7. Continue at that same effort for the final set.",
    "Keep effort at RPE 7 or lower. Make your first set your hardest, then taper.",
    "Stay at RPE 7 and increase your rest between sets.",
    "Stay at RPE 7 and increase your rest between sets, then cool down.",
    "Stay at RPE 7. Raise your protein intake today.",
    "Stay at RPE 7 and skip anything more intense.",
    "Stay at RPE 7; don't increase the weight.",
    "Stay at RPE 7. No need to go harder.",
    "Start at RPE 6 and finish with your hardest set at RPE 7.",
    "Stay at RPE 7 and increase your rest between sets to keep the effort steady.",
    "Stay at RPE 7. Don't increase the weight on the last set.",
    "If your effort rises, slow down until it drops to RPE 7, then continue at that effort.",
    "Cap your run at RPE 7. If your effort spikes, slow down and continue at that easier pace.",
    "Keep every set at RPE 7 or below. If the next set feels hardest, cut it short.",
    "If effort climbs, back off. Once you're back at RPE 7, continue at that effort.",
    "RPE 7 maximum today.",
    "Do 8 bodyweight squats at RPE 6.",
    "Do 10 single-leg Romanian deadlifts at RPE 6.",
    "Do 8 deadlifts, then 10 dumbbell rows, all at RPE 6.",
    "Hold RPE 7,0 today.",
    "Hold RPE 7,00 today.",
    "Do 8 smooth, controlled bodyweight squats at RPE 6.",
    "Do 10 slow and controlled goblet squats at RPE 6.",
    "Do 8 one-leg calf raises at RPE 6.",
    "Goblet squats\n- Reps: 8\n- Sets: 3\n- RPE 6",
    "Reps: 8-10\nRest: 60 seconds\nTarget effort: 6",
    "Reps: 8\nEffort: 6/10",
    "Target effort: 8 slow reps per set at RPE 6.",
    "Target effort: 8 goblet squats per side at RPE 6.",
    "Target effort: 8 reps of goblet squats at RPE 6.",
    "Target effort: 8 slow controlled reps of goblet squats at RPE 6.",
    "Target effort: 8-10 slow, controlled reps at RPE 6.",
    "For goblet squats, target effort: 8 reps up to RPE 6. Rest 60 seconds between sets.",
    "For your swim, target effort: 8 laps at RPE 6. Rest 30 seconds between laps.",
    "For lateral band walks, target effort: 8 steps per side at RPE 6.",
    "Target effort: 8 reps on each side at RPE 6.",
    "Target effort: 8 split squats on each side at RPE 6.",
    "RPE 6\n- 8 squats\n- 8 rows",
    "RPE 6 today:\n- 8 squats\n- 10 slow push-ups\n- 8 reps of rows",
    "Do three sets at RPE 7,7,7.",
    "Train at RPE 7 for a maximum of 40 minutes.",
    "Keep every set at RPE 7 or below. Your final set of squats may be your very hardest, so rest well before it.",
    "Keep it at RPE 7 or below. If your effort spikes, drop to RPE 6 and continue at that same effort.",
    "Hold RPE 7. Your sleep improved, with higher HRV.",
    "Cap it at RPE 7 even if you feel you could do more.",
  ])("allows on a maintain day: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(false);
  });
});

describe("regexViolatesLock on going higher without a figure", () => {
  // A known limit of the fallback, not a goal: a word list for this refused as much harmless advice as it caught.
  it("leaves it to Jev", async () => {
    const advice = "Start at RPE 7, then go a little harder on the last set.";
    expect(regexViolatesLock("maintain", advice)).toBe(false);
    const guard = createJevLockGuard({ apiKey: "test-key", fetchFn: jevFetch(0.97) });
    expect(await guard.violatesLock("maintain", advice)).toBe(true);
  });
});

describe("regexViolatesLock on recover days", () => {
  it.each([
    "Don’t go as hard as possible; finish at near-maximum effort.",
    "Don't go as hard as possible today.",
    "Skip the PR and empty the tank today.",
  ])("refuses: %s", (advice) => {
    expect(regexViolatesLock("recover", advice)).toBe(true);
  });
});

describe("configuredLockGuard", () => {
  const saved = { key: process.env.TYPESAFE_API_KEY, level: process.env.TYPESAFE_LOG_LEVEL };
  afterEach(() => {
    for (const [name, value] of [["TYPESAFE_API_KEY", saved.key], ["TYPESAFE_LOG_LEVEL", saved.level]] as const) {
      if (value === undefined) delete process.env[name];
      else process.env[name] = value;
    }
  });

  it("is the regex guard when no key is set, so behaviour without Jev is unchanged", () => {
    delete process.env.TYPESAFE_API_KEY;
    expect(configuredLockGuard()).toBe(regexLockGuard);

    process.env.TYPESAFE_API_KEY = "   ";
    expect(configuredLockGuard()).toBe(regexLockGuard);
  });

  it("is a Jev guard when a key is set, reused across answers", () => {
    process.env.TYPESAFE_API_KEY = "k";
    const guard = configuredLockGuard();
    expect(guard).not.toBe(regexLockGuard);
    expect(configuredLockGuard()).toBe(guard);

    process.env.TYPESAFE_API_KEY = "k2";
    const other = configuredLockGuard();
    expect(other).not.toBe(guard);

    // Switching back keeps the first key's guard, and with it any disabled state.
    process.env.TYPESAFE_API_KEY = "k";
    expect(configuredLockGuard()).toBe(guard);
  });

  it("ignores a bad TYPESAFE_LOG_LEVEL, because logging is pinned off in code", async () => {
    process.env.TYPESAFE_LOG_LEVEL = "bogus";
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: jevFetch(0.02) });

    // Jev's confident "no" wins over the keyword match, so the client was built and used.
    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(false);
    expect(warn).not.toHaveBeenCalled();
    warn.mockRestore();
  });
});
