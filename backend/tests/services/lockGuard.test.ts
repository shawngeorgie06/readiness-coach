import { afterEach, describe, expect, it, vi } from "vitest";
import { configuredLockGuard, createJevLockGuard, regexLockGuard, regexViolatesLock } from "../../src/services/lockGuard.js";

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
  it("flags hard-session wording on a recover day", () => {
    expect(regexViolatesLock("recover", "Go for a hard PR session today.")).toBe(true);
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

  it("warns once on a rejected key, then keeps using the regex quietly", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const unauthorized: typeof fetch = async () =>
      new Response(JSON.stringify({ error: "bad key" }), { status: 401, headers: { "content-type": "application/json" } });
    const guard = createJevLockGuard({ apiKey: "k", fetchFn: unauthorized });

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
    expect(await guard.violatesLock("recover", "Take it easy today.")).toBe(false);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(warn.mock.calls[0][0]).toMatch(/Jev lock guard/);
    warn.mockRestore();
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

  it("is a Jev guard when a key is set", () => {
    process.env.TYPESAFE_API_KEY = "k";
    expect(configuredLockGuard()).not.toBe(regexLockGuard);
  });

  it("still falls back to the regex when the SDK rejects its own environment", async () => {
    // The SDK constructor throws on a bad TYPESAFE_LOG_LEVEL; that must not take the coach down.
    process.env.TYPESAFE_API_KEY = "k";
    process.env.TYPESAFE_LOG_LEVEL = "bogus";
    const guard = configuredLockGuard();

    expect(await guard.violatesLock("recover", "Go for a hard PR session today.")).toBe(true);
  });
});
