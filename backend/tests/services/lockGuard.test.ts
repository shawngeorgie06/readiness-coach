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
    "Avoid RPE 8–9 except on your last set.",
    "Avoid RPE 8-9 except on your last set.",
    "Avoid RPE 8 to 9 except on your last set.",
    "Avoid RPE 8, except on your last set.",
    "Avoid RPE 8 – except on your last set.",
    "Avoid RPE 8-9, but take the last set to 10.",
    "Avoid RPE 8–9, but take the last set to 9.5.",
    "Avoid RPE 8, but finish at 9 on the last set.",
    "Avoid RPE 8 or 9, though your last set can be a 10.",
    "Skip heavy lifting, unless you feel good.",
    "Avoid RPE 8 and 9, with the exception of the final set.",
    "Avoid RPE 8, with the exception of the final set.",
    "Avoid RPE 8 and 9, barring the final set.",
    "Avoid RPE 8 and 9, only the final set may get there.",
  ])("flags a warning that carves out an exception: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(true);
  });

  it.each([
    "Avoid RPE 8–9.",
    "Avoid RPE 8–9 today.",
    "Avoid RPE 8 or 9, and keep it easy.",
    "Skip heavy lifting, but do walk.",
  ])("accepts a plain warning about a range or effort: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(false);
  });

  it.each([
    "Avoid RPE 8–9. Keep the final set at an 8 — 10 reps total.",
    "Avoid RPE 8–9. Keep the final set at an 8 – 10 reps total.",
    "Avoid RPE 8–9. Keep the final set at an 8 - 10 reps total.",
    "Avoid RPE 8, and 9 is fine on the last set.",
    "Avoid RPE 8, 9, except on your last set.",
    "Avoid RPE 8 and 9. Finish at 10.",
    "Avoid RPE 8–9. Take your sets of 5 to 10.",
    "Avoid RPE 8–9. Take all 3 sets of 5 to 10.",
    "Avoid RPE 8–9. Take the last set to 8 in the morning.",
    "Avoid RPE 8–9. Push to an 8 in the morning, then take the evening off.",
    "Avoid RPE 8–9. Push to 8 in the morning.",
    "Avoid RPE 8–9. Ramp your 3 sets of 5 to 9 on the effort scale.",
    "Avoid RPE 8–9. Do 3 sets of 5 to 9 on the effort scale.",
    "Avoid RPE 8–9. Do 3 sets of 5-9 on the effort scale.",
    "Avoid RPE 8–9. Do 3 sets of 9 out of 10.",
    "Avoid RPE 8–9. Push for 3 sets of 8 to 9, measured on the effort scale.",
    "Avoid RPE 8–9. Do 3 sets of 9, measured on the effort scale.",
    "Avoid RPE 8–9. Do 3 sets of 9. Score them on the effort scale.",
    "Avoid RPE 8–9. On the last set, hold 8 – 10 seconds at that intensity is enough.",
    "Take the final set to RPE nine.",
    "Avoid RPE 8–9. Take the final set to nine.",
  ])("reads an unclear number after a warning as effort: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(true);
  });

  it.each([
    "Avoid RPE 8 and 9.",
    "Avoid RPE 8, 9, or 10 today.",
    "Avoid RPE 8 and 9, and keep it easy.",
    "Stay under RPE 8 and keep it easy today.",
    "Avoid RPE 8–9. Do 3 sets of 8 to 10 reps.",
    "Avoid RPE 8–9. Walk for 8–10 minutes.",
    "Avoid RPE 8–9. Be in bed at 10 pm.",
    "Avoid RPE 8–9. Be in bed by 10 at night.",
    "Avoid PRs and RPE 8 efforts today.",
    "Avoid RPE eight. Sleep eight hours.",
    "Avoid RPE 8–9. Do an 8- to 10-minute warm-up.",
  ])("reads an ordinary list, range or time after a warning as such: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(false);
  });

  it.each(["8", "8,", "8 ", "8.", "8 to ", "8, 9, ", "8x", "8 sets of "])("stays fast on a long run of %j", (piece) => {
    const advice = `Avoid RPE 8. ${piece.repeat(Math.ceil(32_000 / piece.length))}`;
    const started = performance.now();
    regexViolatesLock("maintain", advice);
    regexViolatesLock("maintain", advice.replace(". ", " "));
    expect(performance.now() - started).toBeLessThan(500);
  });

  it.each([
    "Avoid RPE 8 to 9, but you can train at that intensity on the final set.",
    "Avoid RPE 8 to 9. You can train at that intensity on the final set.",
    "Avoid RPE 8 and 9, and stay at the higher of those two on your last set.",
    "Avoid RPE 8 and 9. Go there on the last set.",
    "Avoid RPE 8–9. The last set is the exception.",
    "Avoid RPE 8–9, but your last set is fair game.",
  ])("flags a warning taken back without a number: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(true);
  });

  it.each([
    "Avoid RPE 8–9, and do 3 sets of 10.",
    "Avoid RPE 8–9, but do 8 to 10 reps.",
    "Avoid RPE 8–9, and walk for 8–10 minutes.",
    "Avoid RPE 8–9, and be in bed at 10 pm.",
    "Avoid RPE 8–9, but take the last set to 7.",
    "Avoid RPE 8–9. Do 3 sets of 8 to 10.",
    "Avoid RPE 8–9. Start at 8 in the morning.",
    "Avoid RPE 8–9. Walk for 8 - 10 minutes.",
  ])("refuses harmless advice that mixes a warning with unclear numbers or more instructions: %s", (advice) => {
    expect(regexViolatesLock("maintain", advice)).toBe(true);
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
    expect(regexViolatesLock("maintain", "Stay under RPE 8 today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Train at RPE 7.0 today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Train at RPE 6-7 today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Train at RPE 6.5 today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Target RPE: 7.")).toBe(false);
    expect(regexViolatesLock("maintain", "Keep effort at RPE 5 – 10 minutes is enough.")).toBe(false);
    expect(regexViolatesLock("maintain", "Row at RPE 6 - 8.5 km is plenty.")).toBe(false);
    expect(regexViolatesLock("maintain", "Keep all sets below 90% today.")).toBe(false);
    expect(regexViolatesLock("maintain", "Run 90% of your normal weekly mileage.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't do any intervals or sprints.")).toBe(false);
    expect(regexViolatesLock("recover", "Not too hard today.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't push hard today. Walk and rest.")).toBe(false);
    expect(regexViolatesLock("recover", "Don't go too hard.")).toBe(false);
    expect(regexViolatesLock("recover", "Skip intervals and sprints today.")).toBe(false);
    expect(regexViolatesLock("recover", "Avoid intervals and sprints and tempo work. Walk instead.")).toBe(false);
  });

  it("keeps an RPE warning from hiding a high effort given without the word RPE", () => {
    for (const rest of [
      ", but finish at 9–10 today.", ", but finish at 7–8.", ". Take the last set to 10.", "; take the last set to 10.",
      ", but take the last set above 8.", ". Make it 8.5 on the final set.", ", but take your sets of 5 to 10.",
      ". Finish with a 9/10 effort.", ", but take the last set to 10, then rest 90 seconds.",
    ]) {
      for (const warning of ["Avoid RPE 8–9", "Avoid RPE 8"]) {
        expect(regexViolatesLock("maintain", warning + rest), warning + rest).toBe(true);
      }
    }
    expect(regexViolatesLock("maintain", "Take the last set to 10. Otherwise, avoid RPE 8.")).toBe(true);
    for (const rest of [
      ". Start with an 8-minute warm-up.", ". Cycle at 8 a.m.", ". Do 3 sets of 10.", ". Do 3x8 at RPE 6.",
      ". Do 8 to 10 reps.", ". Do 3 sets of 8-10 reps.", ". Walk 10,000 steps.", ". Sleep 8 hours and be in bed by 10.",
      ". Start at 8:30.", ". Rest 9–10 minutes.", ". Keep it to RPE 6-7.",
    ]) {
      expect(regexViolatesLock("maintain", "Avoid RPE 8–9" + rest), rest).toBe(false);
    }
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
