# Product principles

Readiness Coach answers one question each morning: should I push, maintain or recover today? It is a personal training aid, not a medical device.

## Principles

1. **Fixed rules decide. The coach explains.** The score comes from Recovery (40), Sleep (35) and Load (25). The language model never sets it.
2. **The coach must never make the day harder.** It may suggest doing less than the locked decision, not more. Code enforces this for the decision itself. Its wording is not fully covered: chat answers and the daily note's text are checked, with limits described in the [threat model](SECURITY.md). A part that fails is replaced with fixed wording, and on Recover days the note's training advice and the line under it are always fixed wording.
3. **Overrides only lower the decision.** Very short sleep, a sharp drop in heart-rate variability with a raised resting heart rate, or two hard days in a row lead to Recover. With under 14 days of history, or without that day's heart-rate variability or resting heart rate, the most it says is Maintain. If the night is not over and holds under an hour of sleep, Today shows the previous night's result, marked as pending, instead of applying the short-sleep rule.
4. **Never invent a number.** Figures come from recorded data. If data is missing, say so. A missing heart-rate variability or resting heart rate reading scores the same as a normal day and never counts as a drop, but it holds the day at Maintain. One gap remains: nothing checks the figures in text written by the model.
5. **Show doubt.** Calibrating, low-confidence, stale and offline states stay visible.
6. **Every number has a meaning.** Say what it is, which period it covers, and how it compares with this person's normal.

The exact thresholds live in the backend scoring code. Changing one is a product decision, so ask the owner.

## Not goals

Medical claims or diagnosis, social features, food logging, and an Apple Watch app.

## Traps

- Do not open a past date through `/v1/today`. That can overwrite the saved score and start a paid model call. Use the history endpoints.
- The coach conversation is not saved after it closes. That is intentional.

## Speed targets

| What | Target | Last measured | How to check |
| --- | --- | --- | --- |
| API reads | 95% under 300 ms | Under 61 ms on a local Mac | `npm run measure:api` in `backend`, with the arguments and test data in [the October report](perf/2026-10-23-phase1.md) |
| `/v1/body?days=30` response | Under 50 KB | 8.6 KB | Same |
| App open with saved data | Under 500 ms | 118 ms on an iPhone 15 Pro, 182 ms in the simulator (debug builds) | Same report |
| Tab already visited | Under 100 ms | 26 to 41 ms in the simulator (debug build) | Same report |
| Pull request checks | 90% of passing runs under 5 minutes | About 1 minute | GitHub Actions run times |

Local API times leave out the network and Vercel starting up, so they do not show what the phone sees. `/v1/sleep?days=90` returned 246 KB with sample data and is the first response to shrink if Sleep feels slow.
