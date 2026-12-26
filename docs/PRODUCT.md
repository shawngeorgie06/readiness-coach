# Product principles

Readiness Coach answers one question each morning: should I push, maintain or recover today? It is a personal training aid, not a medical device.

## Principles

1. **Fixed rules decide. The coach explains.** The score comes from Recovery (40), Sleep (35) and Load (25). The language model never sets it.
2. **The coach can never make the day harder.** It may suggest doing less than the locked decision, not more.
3. **Overrides only lower the decision.** Very short sleep, a sharp drop in heart-rate variability with a raised resting heart rate, or several hard days in a row lead to Recover. With under 14 days of history, the most it says is Maintain.
4. **Never invent a number.** Every figure comes from the server. If data is missing, say so.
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
| API reads | 95% under 300 ms | Under 61 ms on a local Mac | `npm run seed:perf`, then `npm run measure:api` in `backend` |
| `/v1/body` response | Under 50 KB | 8.6 KB | Same |
| App open with saved data | Under 500 ms | 168 ms | Method in [docs/perf](perf) |
| Tab already visited | Under 100 ms | About 52 ms | Same |
| Pull request checks | 90% of passing runs under 5 minutes | About 1 minute | GitHub Actions run times |

Local API times leave out the network and Vercel starting up, so they do not show what the phone sees. `/v1/sleep?days=90` returned 246 KB with sample data and is the first response to shrink if Sleep feels slow.
