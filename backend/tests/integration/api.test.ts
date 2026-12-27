import request from "supertest";
import { afterAll, beforeEach, describe, expect, it, vi } from "vitest";
import { createApp } from "../../src/app.js";
import { prisma } from "../../src/db.js";
import { resetTestDatabase } from "../helpers/testDatabase.js";

const TOKEN = process.env.API_TOKEN ?? "integration-test-token";
const authorization = `Bearer ${TOKEN}`;
const INTEGRATION_USER_ID = "integration-user";
const app = createApp({
  apiToken: TOKEN,
  apiTokenUserId: INTEGRATION_USER_ID,
  sessionSecret: "t".repeat(32),
});
const date = "2026-07-10";

const syncPayload = {
  userId: INTEGRATION_USER_ID,
  samples: [
    {
      hkUuid: "sleep-core",
      type: "sleep_analysis",
      startAt: "2026-07-09T22:00:00.000Z",
      endAt: "2026-07-10T02:00:00.000Z",
      metadata: { stage: "core" },
    },
    {
      hkUuid: "sleep-deep",
      type: "sleep_analysis",
      startAt: "2026-07-10T02:00:00.000Z",
      endAt: "2026-07-10T04:00:00.000Z",
      metadata: { stage: "deep" },
    },
    {
      hkUuid: "sleep-rem",
      type: "sleep_analysis",
      startAt: "2026-07-10T04:00:00.000Z",
      endAt: "2026-07-10T06:00:00.000Z",
      metadata: { stage: "rem" },
    },
    {
      hkUuid: "hrv-baseline",
      type: "hrv_sdnn",
      startAt: "2026-06-15T07:00:00.000Z",
      endAt: "2026-06-15T07:00:00.000Z",
      value: 50,
      unit: "ms",
    },
    {
      hkUuid: "hrv-current",
      type: "hrv_sdnn",
      startAt: "2026-07-10T07:00:00.000Z",
      endAt: "2026-07-10T07:00:00.000Z",
      value: 55,
      unit: "ms",
    },
    {
      hkUuid: "rhr-baseline",
      type: "resting_heart_rate",
      startAt: "2026-06-15T07:05:00.000Z",
      endAt: "2026-06-15T07:05:00.000Z",
      value: 54,
      unit: "count/min",
    },
    {
      hkUuid: "rhr-current",
      type: "resting_heart_rate",
      startAt: "2026-07-10T07:05:00.000Z",
      endAt: "2026-07-10T07:05:00.000Z",
      value: 53,
      unit: "count/min",
    },
  ],
  workouts: [],
};

beforeEach(async () => {
  await resetTestDatabase();
});

afterAll(async () => {
  await prisma.$disconnect();
});

describe("backend API integration", () => {
  it("reports healthy with the real PostgreSQL connection", async () => {
    await request(app).get("/health").expect(200, { ok: true });
  });

  it("enforces bearer authentication", async () => {
    await request(app).get(`/v1/today?userId=integration-user&date=${date}`).expect(401);
    await request(app)
      .get(`/v1/today?userId=integration-user&date=${date}`)
      .set("Authorization", "Bearer invalid")
      .expect(401);
  });

  it("rejects invalid sync input", async () => {
    await request(app)
      .post("/v1/sync")
      .set("Authorization", authorization)
      .send({ userId: "", samples: [], workouts: [] })
      .expect(400);
  });

  it("returns 404 for an unknown user", async () => {
    await request(app)
      .get(`/v1/today?userId=unknown&date=${date}`)
      .set("Authorization", authorization)
      .expect(404, { error: "user_not_found" });
  });

  it("syncs idempotently and persists a Today score", async () => {
    const first = await request(app)
      .post("/v1/sync")
      .set("Authorization", authorization)
      .send(syncPayload)
      .expect(200);

    expect(first.body).toEqual({
      ok: true,
      samples: syncPayload.samples.length,
      workouts: 0,
    });

    const updatedPayload = {
      ...syncPayload,
      samples: syncPayload.samples.map((sample) =>
        sample.hkUuid === "hrv-current" ? { ...sample, value: 56 } : sample,
      ),
    };

    await request(app)
      .post("/v1/sync")
      .set("Authorization", authorization)
      .send(updatedPayload)
      .expect(200);

    expect(
      await prisma.healthSample.count({
        where: { userId: syncPayload.userId, hkUuid: "hrv-current" },
      }),
    ).toBe(1);
    expect(
      await prisma.healthSample.findUnique({
        where: {
          userId_hkUuid: {
            userId: syncPayload.userId,
            hkUuid: "hrv-current",
          },
        },
      }),
    ).toMatchObject({ value: 56 });

    const today = await request(app)
      .get(`/v1/today?userId=${syncPayload.userId}&date=${date}`)
      .set("Authorization", authorization)
      .expect(200);

    expect(today.body).toMatchObject({
      date,
      calibrating: false,
      confidence: "high",
      missing: [],
      pillars: {
        sleep: { score: expect.any(Number), drivers: expect.any(Array) },
        recovery: { score: expect.any(Number), drivers: expect.any(Array) },
        load: { score: expect.any(Number), drivers: expect.any(Array) },
      },
      advisor: {
        decision: expect.stringMatching(/^(push|maintain|recover)$/),
        source: "template",
      },
    });
    expect(today.body.readiness).toEqual(expect.any(Number));
    expect(today.body.decision).toMatch(/^(push|maintain|recover)$/);

    expect(
      await prisma.dailyScore.count({
        where: { userId: syncPayload.userId, date: new Date(`${date}T00:00:00.000Z`) },
      }),
    ).toBe(1);
  });

  it("treats a day without HRV as unknown, not as zero", async () => {
    const samples = syncPayload.samples
      .filter((sample) => sample.hkUuid !== "hrv-current")
      .map((sample) => (sample.hkUuid === "rhr-current" ? { ...sample, value: 62 } : sample));
    await request(app).post("/v1/sync").set("Authorization", authorization).send({ ...syncPayload, samples }).expect(200);
    const today = await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization).expect(200);

    expect(today.body.missing).toEqual(["hrv"]);
    expect(today.body.confidence).toBe("low");
    expect(today.body.overridesApplied).not.toContain("hrv_rhr_stress");
    expect(today.body.pillars.recovery.drivers[0].text).toBe("No HRV reading for this day");
    expect(JSON.stringify(today.body)).not.toContain("0ms (");
    expect(today.body.baselines.hrv).toMatchObject({ today: null, baseline30d: 50 });
  });

  it.each([
    ["HRV", "hrv-current", "hrv"],
    ["resting heart rate", "rhr-current", "resting_heart_rate"],
  ])("holds a strong day at maintain until its %s arrives", async (_name, hkUuid, missing) => {
    // A raised HRV and a low pulse, so either one alone still leaves a Push score.
    const strong = syncPayload.samples.map((sample) =>
      sample.hkUuid === "hrv-current" ? { ...sample, value: 60 } : sample.hkUuid === "rhr-current" ? { ...sample, value: 50 } : sample);
    const readAfterSync = async (samples: typeof strong) => {
      await request(app).post("/v1/sync").set("Authorization", authorization).send({ ...syncPayload, samples }).expect(200);
      return (await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization).expect(200)).body;
    };

    const early = await readAfterSync(strong.filter((sample) => sample.hkUuid !== hkUuid));
    expect(early.readiness).toBeGreaterThanOrEqual(75);
    expect(early).toMatchObject({
      decision: "maintain",
      missing: [missing],
      overridesApplied: ["missing_recovery_cap"],
      advisor: { decision: "maintain" },
    });
    expect(early.advisor.why[0]).toBe("A recovery reading is missing for this day, so the call can't be Push.");

    // A model note written under other overrides is not shown for this read, and is not rewritten either.
    const where = { userId_date: { userId: syncPayload.userId, date: new Date(`${date}T00:00:00.000Z`) } };
    const { noteJson } = await prisma.advisorNote.findUniqueOrThrow({ where });
    await prisma.advisorNote.update({ where, data: { source: "llm", noteJson: { ...(noteJson as object), overrides: ["calibrating_cap"], why: ["Your new baseline holds you back."] } } });
    const saved = await prisma.advisorNote.findUniqueOrThrow({ where });
    const reread = (await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization).expect(200)).body;
    expect(reread.advisor).toEqual(early.advisor);
    expect(await prisma.advisorNote.findUniqueOrThrow({ where })).toEqual(saved);

    // History caps a Push saved before the cap existed, and keeps its score whatever this reader's time zone would give.
    const old = await prisma.dailyScore.update({ where, data: { decision: "push", readiness: 92 } });
    const history = await request(app).get(`/v1/history?days=1&date=${date}`).set("Authorization", authorization).expect(200);
    expect(history.body.data.at(-1)).toMatchObject({ date, decision: "maintain", readiness: 92 });
    expect(await prisma.dailyScore.findUniqueOrThrow({ where })).toEqual(old);

    const complete = await readAfterSync(strong);
    expect(complete).toMatchObject({ decision: "push", missing: [], overridesApplied: [], advisor: { decision: "push" } });
  });

  it("stops saying a reading is missing once it arrives, even while the other still is", async () => {
    const whyAfterSync = async (left: string[]) => {
      const samples = syncPayload.samples.filter((sample) => !left.includes(sample.hkUuid));
      await request(app).post("/v1/sync").set("Authorization", authorization).send({ ...syncPayload, samples }).expect(200);
      const { body } = await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization).expect(200);
      expect(body.decision).toBe("maintain");
      return body.advisor.why.join("\n");
    };

    const hrvMissing = "No heart-rate variability was recorded";
    expect(await whyAfterSync(["hrv-current", "rhr-current"])).toContain(hrvMissing);
    const partial = await whyAfterSync(["rhr-current"]);
    expect(partial).not.toContain(hrvMissing);
    expect(partial).toContain("A recovery reading is missing");
  });

  it("does not rewrite the shared note when two clients count sleep differently", async () => {
    // Slept 06:00 to 10:00 Pacific: after the UTC window closes, inside the Pacific one.
    const samples = [
      ...syncPayload.samples.filter((sample) => !sample.hkUuid.startsWith("sleep-")),
      { ...syncPayload.samples[0], startAt: `${date}T13:00:00.000Z`, endAt: `${date}T17:00:00.000Z` },
    ];
    await request(app).post("/v1/sync").set("Authorization", authorization).send({ ...syncPayload, samples }).expect(200);
    const read = async (tz: number) => {
      const { body } = await request(app).get(`/v1/today?date=${date}&tz=${tz}`).set("Authorization", authorization).expect(200);
      expect(body).toMatchObject({ decision: "recover", overridesApplied: ["sleep_under_5h"] });
      const note = await prisma.advisorNote.findUniqueOrThrow({
        where: { userId_date: { userId: syncPayload.userId, date: new Date(`${date}T00:00:00.000Z`) } },
      });
      return { missing: body.missing, note };
    };

    const web = await read(0);
    const phone = await read(-420);
    expect(web.missing).toEqual(["sleep"]);
    expect(phone.missing).toEqual([]);
    expect(phone.note).toEqual(web.note);
    expect((await read(0)).note).toEqual(web.note);
  });

  it("explains the cap only to the client it applies to", async () => {
    // Eight hours of sleep, all inside the Pacific window but cut short by the UTC one, so only Pacific reaches a Push score.
    const samples = [
      ...syncPayload.samples
        .filter((sample) => !sample.hkUuid.startsWith("sleep-") && sample.hkUuid !== "rhr-current")
        .map((sample) => (sample.hkUuid === "hrv-current" ? { ...sample, value: 60 } : sample)),
      { ...syncPayload.samples[0], startAt: `${date}T07:00:00.000Z`, endAt: `${date}T15:00:00.000Z` },
    ];
    await request(app).post("/v1/sync").set("Authorization", authorization).send({ ...syncPayload, samples }).expect(200);
    const where = { userId_date: { userId: syncPayload.userId, date: new Date(`${date}T00:00:00.000Z`) } };
    const read = async (tz: number) =>
      (await request(app).get(`/v1/today?date=${date}&tz=${tz}`).set("Authorization", authorization).expect(200)).body;

    const capped = await read(-420);
    expect(capped).toMatchObject({ decision: "maintain", overridesApplied: ["missing_recovery_cap"] });
    // The model may give the cap as its only reason, in its own words.
    const { noteJson } = await prisma.advisorNote.findUniqueOrThrow({ where });
    const why = ["You qualify to push, but a missing resting heart rate caps you."];
    await prisma.advisorNote.update({ where, data: { source: "llm", noteJson: { ...(noteJson as object), why } } });
    const saved = await prisma.advisorNote.findUniqueOrThrow({ where });

    const uncapped = await read(0);
    expect(uncapped).toMatchObject({ decision: "maintain", overridesApplied: [] });
    expect(uncapped.advisor.why.length).toBeGreaterThan(0);
    expect(uncapped.advisor.why.join("\n")).not.toMatch(/caps you|can't be Push/);
    expect((await read(-420)).advisor.why).toEqual(why);
    expect(await prisma.advisorNote.findUniqueOrThrow({ where })).toEqual(saved);

    // Advice more cautious than the call holds for both.
    await prisma.advisorNote.update({ where, data: { noteJson: { ...(saved.noteJson as object), decision: "recover" } } });
    expect((await read(0)).advisor.decision).toBe("recover");
  });

  it("scores a saved day again when missing HRV was counted as zero", async () => {
    const where = { userId_date: { userId: syncPayload.userId, date: new Date(`${date}T00:00:00.000Z`) } };
    const read = async () => {
      const history = await request(app).get(`/v1/history?days=1&date=${date}`).set("Authorization", authorization).expect(200);
      return history.body.data.at(-1);
    };
    const saved = { recoveryScore: 1, readiness: 1, decision: "recover" };
    const saveOldScore = async () => {
      const { drivers } = await prisma.dailyScore.findUniqueOrThrow({ where });
      await prisma.dailyScore.update({
        where,
        data: { ...saved, drivers: { ...(drivers as object), recovery: [{ text: "HRV 0ms · below your normal" }] } },
      });
    };

    // A real reading can round to zero; that score is kept.
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);
    await read();
    await saveOldScore();
    expect(await read()).toMatchObject(saved);

    await prisma.healthSample.deleteMany({ where: { userId: syncPayload.userId, hkUuid: "hrv-current" } });
    const rescored = await read();
    expect(rescored.hrvMs).toBeNull();
    expect(rescored.recoveryScore).toBeGreaterThan(1);
    const { drivers } = await prisma.dailyScore.findUniqueOrThrow({ where });
    expect(JSON.stringify(drivers)).not.toContain("HRV 0ms");
  });

  it("replaces a saved note from before the current wording, whoever wrote it", async () => {
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);
    const read = async () =>
      (await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization).expect(200)).body;
    const { decision } = await read();
    const where = { userId_date: { userId: syncPayload.userId, date: new Date(`${date}T00:00:00.000Z`) } };
    const noteJson = { decision: "recover", why: ["HRV 0ms"], prescription: "Do heavy squats", ifIgnored: "Nothing" };
    const cautious = { decision: "recover", source: "template", prescription: expect.stringContaining("Walk") };
    expect(decision).not.toBe("recover");

    // The model's more cautious decision stays; the unchecked text does not. It stays on the next read too.
    await prisma.advisorNote.update({ where, data: { decision, noteJson, source: "llm" } });
    expect((await read()).advisor).toMatchObject(cautious);
    expect((await read()).advisor).toMatchObject(cautious);

    // It also stays when the score has moved since.
    const other = decision === "push" ? "maintain" : "push";
    await prisma.advisorNote.update({ where, data: { decision: other, noteJson, source: "llm" } });
    expect((await read()).advisor).toMatchObject(cautious);

    // And through later moves, even after a score that was itself Recover.
    for (const moved of [other, "recover", other]) {
      const row = await prisma.advisorNote.findUniqueOrThrow({ where });
      await prisma.advisorNote.update({ where, data: { decision: moved, noteJson: row.noteJson as object } });
      expect((await read()).advisor).toMatchObject(cautious);
    }

    // A fixed note only repeats the score it was written for, so it follows today's.
    await prisma.advisorNote.update({ where, data: { decision: "recover", noteJson, source: "template" } });
    const refreshed = (await read()).advisor;
    expect(refreshed).toMatchObject({ decision, source: "template" });
    expect(refreshed.why).not.toContain("HRV 0ms");

    await prisma.advisorNote.update({ where, data: { decision, noteJson: { ...noteJson, prescription: "Rest", wordingVersion: 3, basis: [], overrides: [] }, source: "llm" } });
    expect((await read()).advisor).toEqual({ decision: "recover", why: ["HRV 0ms"], prescription: "Rest", ifIgnored: "Nothing", source: "llm" });
  });

  it("keeps the first saved note when two first reads overlap", async () => {
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);
    const read = async () =>
      (await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization).expect(200)).body.advisor;
    const reply = (decision: string) => new Response(JSON.stringify({
      choices: [{ message: { content: JSON.stringify({ decision, why: ["Sleep"], prescription: "Walk", ifIgnored: "Tired" }) } }],
    }));
    let release!: () => void;
    const firstDone = new Promise<void>((resolve) => { release = resolve; });
    let started!: () => void;
    const slowStarted = new Promise<void>((resolve) => { started = resolve; });
    const llm = vi.fn()
      .mockImplementationOnce(async () => { started(); await firstDone; return reply("push"); })
      .mockImplementationOnce(async () => reply("recover"));
    vi.stubEnv("LLM_API_KEY", "test");
    vi.stubEnv("TYPESAFE_API_KEY", "");
    vi.stubGlobal("fetch", llm);
    try {
      const slow = read();
      await slowStarted;
      const first = await read();
      release();
      expect(first.decision).toBe("recover");
      expect(await slow).toEqual(first);
      expect(await read()).toEqual(first);
      expect(llm).toHaveBeenCalledTimes(2);
    } finally {
      release();
      vi.unstubAllGlobals();
      vi.unstubAllEnvs();
    }
  });

  it("leaves a night that is still pending out of history, even with a saved score", async () => {
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-07-11T13:00:00.000Z") });
    try {
      const get = async (path: string) => (await request(app).get(path).set("Authorization", authorization).expect(200)).body;
      const dates = (body: { data: Array<{ date: string }> }) => body.data.map((point) => point.date);
      expect((await get("/v1/today?date=2026-07-11")).sleepPending).toBe(false);
      expect(dates(await get("/v1/history?days=2&date=2026-07-11"))).toEqual([date, "2026-07-11"]);
      expect((await get("/v1/today?date=2026-07-11&tz=-300")).sleepPending).toBe(true);
      expect(dates(await get("/v1/history?days=2&date=2026-07-11&tz=-300"))).toEqual([date]);
    } finally {
      vi.useRealTimers();
    }
  });

  it("baselines agree with the recovery driver", async () => {
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);
    const today = await request(app)
      .get(`/v1/today?userId=${syncPayload.userId}&date=${date}`)
      .set("Authorization", authorization)
      .expect(200);

    const driver = today.body.pillars.recovery.drivers.find(
      (d: { detail: string }) => /30-day average of \d+ms/.test(d.detail),
    );
    const fromDriver = Number(/30-day average of (\d+)ms/.exec(driver.detail)![1]);
    expect(Math.round(today.body.baselines.hrv.baseline30d)).toBe(fromDriver);
    expect(today.body.baselines.hrv.recent14d).toHaveLength(14);

    // The served status is the driver's own call, not something to re-derive from rounded numbers.
    const qualifier = /· (above your normal|below your normal|normal for you)$/.exec(driver.text)![1];
    const expected = { "above your normal": "above", "below your normal": "below", "normal for you": "within" }[qualifier];
    expect(today.body.baselines.hrv.position).toBe(expected);
    for (const key of ["restingHr", "sleepHours", "load7d"]) {
      expect(today.body.baselines[key]).toHaveProperty("position");
    }
  });

  it("returns private no-store, a weak ETag, and 304 on If-None-Match", async () => {
    await request(app)
      .post("/v1/sync")
      .set("Authorization", authorization)
      .send(syncPayload)
      .expect(200);

    const first = await request(app).get(`/v1/today?date=${date}`).set("Authorization", authorization);
    expect(first.status).toBe(200);
    expect(first.headers["cache-control"]).toBe("private, no-store");
    expect(first.headers.etag).toMatch(/^W\//);
    const second = await request(app)
      .get(`/v1/today?date=${date}`)
      .set("Authorization", authorization)
      .set("If-None-Match", first.headers.etag);
    expect(second.status).toBe(304);
  });

  it("history and today agree for tz=-240", async () => {
    // 01:00-08:52 EDT Watch night: at tz 0 the tail after 12:00Z leaks into the next day.
    const nightDate = "2026-07-15";
    await request(app)
      .post("/v1/sync")
      .set("Authorization", authorization)
      .send({
        userId: INTEGRATION_USER_ID,
        samples: [
          {
            hkUuid: "tz-night",
            type: "sleep_analysis",
            startAt: "2026-07-15T05:00:00.000Z",
            endAt: "2026-07-15T12:52:00.000Z",
            metadata: { stage: "core" },
          },
        ],
        workouts: [],
      })
      .expect(200);

    const today = await request(app).get(`/v1/today?date=${nightDate}&tz=-240`).set("Authorization", authorization);
    expect(today.status).toBe(200);
    await prisma.dailyScore.deleteMany({}); // force the history backfill path
    const history = await request(app)
      .get(`/v1/history?days=1&date=${nightDate}&tz=-240`)
      .set("Authorization", authorization);
    expect(history.status).toBe(200);
    expect(history.body.data.at(-1).readiness).toBe(today.body.readiness);
  });

  it("returns each day's sleep, HRV, resting heart rate and strain with history", async () => {
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);
    const history = await request(app)
      .get(`/v1/history?days=1&date=${date}`)
      .set("Authorization", authorization)
      .expect(200);
    expect(history.body.data).toHaveLength(1);
    expect(history.body.data[0]).toMatchObject({
      date,
      sleepHours: 8,
      hrvMs: 55,
      restingHrBpm: 53,
      strain: 0,
    });
  });

  it("returns 404 deleting an unknown user", async () => {
    await request(app)
      .delete("/v1/user?userId=unknown")
      .set("Authorization", authorization)
      .expect(404, { error: "user_not_found" });
  });

  it("plans, moves, undoes, keeps and deletes a session, scoped to its user", async () => {
    await request(app).post("/v1/sync").set("Authorization", authorization).send(syncPayload).expect(200);

    await request(app)
      .post("/v1/plans")
      .set("Authorization", authorization)
      .send({ date: "2026-07-11", title: "Hard intervals", minutes: 0, effort: "hard" })
      .expect(400, { error: "invalid_plan" });

    const created = await request(app)
      .post("/v1/plans")
      .set("Authorization", authorization)
      .send({ date: "2026-07-11", title: "  Hard intervals ", minutes: 52, effort: "hard" })
      .expect(201);
    expect(created.body).toMatchObject({
      date: "2026-07-11", title: "Hard intervals", minutes: 52, effort: "hard", movedFrom: null, kept: false,
    });
    const id = created.body.id as string;

    const moved = await request(app)
      .patch(`/v1/plans/${id}`)
      .set("Authorization", authorization)
      .send({ date: "2026-07-12", movedFrom: "2026-07-11" })
      .expect(200);
    expect(moved.body).toMatchObject({ date: "2026-07-12", movedFrom: "2026-07-11" });

    const listed = await request(app)
      .get("/v1/plans?from=2026-07-10&to=2026-07-16")
      .set("Authorization", authorization)
      .expect(200);
    expect(listed.headers["cache-control"]).toBe("private, no-store");
    expect(listed.body.data.map((plan: { id: string }) => plan.id)).toEqual([id]);

    const undone = await request(app)
      .patch(`/v1/plans/${id}`)
      .set("Authorization", authorization)
      .send({ date: "2026-07-11", movedFrom: null })
      .expect(200);
    expect(undone.body).toMatchObject({ date: "2026-07-11", movedFrom: null });

    const kept = await request(app)
      .patch(`/v1/plans/${id}`)
      .set("Authorization", authorization)
      .send({ kept: true })
      .expect(200);
    expect(kept.body.kept).toBe(true);

    await prisma.user.create({ data: { id: "someone-else" } });
    const theirs = await prisma.plannedSession.create({
      data: { userId: "someone-else", date: new Date("2026-07-11T00:00:00.000Z"), title: "Theirs", minutes: 30, effort: "easy" },
    });
    await request(app)
      .patch(`/v1/plans/${theirs.id}`)
      .set("Authorization", authorization)
      .send({ kept: true })
      .expect(404, { error: "plan_not_found" });
    await request(app).delete(`/v1/plans/${theirs.id}`).set("Authorization", authorization).expect(404);
    const outside = await request(app)
      .get("/v1/plans?from=2026-07-10&to=2026-07-16")
      .set("Authorization", authorization)
      .expect(200);
    expect(outside.body.data.map((plan: { id: string }) => plan.id)).toEqual([id]);
    expect((await prisma.plannedSession.findUnique({ where: { id: theirs.id } }))?.kept).toBe(false);

    await request(app).delete(`/v1/plans/${id}`).set("Authorization", authorization).expect(204);
    await request(app).delete(`/v1/plans/${id}`).set("Authorization", authorization).expect(404);
  });

  it("refuses to plan before the user has synced", async () => {
    await request(app)
      .post("/v1/plans")
      .set("Authorization", authorization)
      .send({ date: "2026-07-11", title: "Easy run", minutes: 30, effort: "easy" })
      .expect(404, { error: "user_not_found" });
  });

  it("deletes a user and all associated data", async () => {
    const payloadWithWorkout = {
      ...syncPayload,
      workouts: [
        {
          hkUuid: "run-1",
          sport: "running",
          startAt: "2026-07-10T12:00:00.000Z",
          endAt: "2026-07-10T12:30:00.000Z",
          durationMin: 30,
          avgHrBpm: 150,
          calories: 300,
        },
      ],
    };

    await request(app)
      .post("/v1/sync")
      .set("Authorization", authorization)
      .send(payloadWithWorkout)
      .expect(200);
    await request(app)
      .get(`/v1/today?userId=${syncPayload.userId}&date=${date}`)
      .set("Authorization", authorization)
      .expect(200);

    expect(
      await prisma.workout.count({ where: { userId: syncPayload.userId } }),
    ).toBe(1);
    expect(
      await prisma.advisorNote.count({ where: { userId: syncPayload.userId } }),
    ).toBe(1);
    await request(app)
      .post("/v1/plans")
      .set("Authorization", authorization)
      .send({ date: "2026-07-11", title: "Easy run", minutes: 30, effort: "easy" })
      .expect(201);

    await request(app)
      .delete(`/v1/user?userId=${syncPayload.userId}`)
      .set("Authorization", authorization)
      .expect(200, { ok: true });

    expect(await prisma.user.findUnique({ where: { id: syncPayload.userId } })).toBeNull();
    expect(
      await prisma.healthSample.count({ where: { userId: syncPayload.userId } }),
    ).toBe(0);
    expect(
      await prisma.dailyScore.count({ where: { userId: syncPayload.userId } }),
    ).toBe(0);
    expect(
      await prisma.workout.count({ where: { userId: syncPayload.userId } }),
    ).toBe(0);
    expect(
      await prisma.advisorNote.count({ where: { userId: syncPayload.userId } }),
    ).toBe(0);
    expect(
      await prisma.plannedSession.count({ where: { userId: syncPayload.userId } }),
    ).toBe(0);

    await request(app)
      .delete(`/v1/user?userId=${syncPayload.userId}`)
      .set("Authorization", authorization)
      .expect(404, { error: "user_not_found" });
  });
});
