---
name: verify
description: Check that a Readiness Coach change works in the backend, web dashboard or iOS app. Use after changing code in backend/, web/ or ios/, before opening or updating a pull request, or when asked to run or test the app.
---

# Verify Readiness Coach

Run the sections for the parts you changed. If the shape of an API response changed, run all three. The checks in different sections do not depend on each other, so run them at the same time.

Never use the production database or a real API token. Never print `ios/ReadinessCoach/Secrets.swift`. It is gitignored and can hold a real token.

## Backend

Needs Node 22 or later and PostgreSQL 16. Run everything in one shell session, or set the variables again in each new one.

The integration tests empty their tables, so they must never reach another database. This server listens only on a socket inside its own folder, so nothing else can be reached by mistake. If it does not start, stop and read `$PGTMP/log`. `PGBIN` is the folder that holds `initdb`.

```bash
export LLM_API_KEY= TYPESAFE_API_KEY=      # empty, so no request goes to a paid or real service
PGBIN="$(dirname "$(command -v initdb || echo ~/.local/pgsql/bin/initdb)")"
PGTMP="$(mktemp -d /tmp/rcpg.XXXX)"; echo "$PGTMP"
"$PGBIN/initdb" -D "$PGTMP/data" -U postgres -A trust >/dev/null &&
  "$PGBIN/pg_ctl" -D "$PGTMP/data" -l "$PGTMP/log" -w start -o "-k $PGTMP -c listen_addresses="
```

Checks, from `backend/`:

```bash
npm ci
npx tsc --noEmit
npm test
TEST_DATABASE_URL="postgresql://postgres@localhost/readiness_coach_test?host=$PGTMP" npm run test:integration
```

Then call the real API with sample data:

```bash
export DATABASE_URL="postgresql://postgres@localhost/readiness_coach_dev?host=$PGTMP" PORT=4010 \
  API_TOKEN=local-verify-token API_TOKEN_USER_ID=user_1 APPLE_BUNDLE_ID=com.example.local \
  SESSION_SECRET=local-verify-session-secret-0123456789 CORS_ORIGIN=http://127.0.0.1:5173
npx prisma migrate deploy && npm run seed:demo
npm run dev        # leave running; use another shell for the requests
```

```bash
curl -s http://127.0.0.1:4010/                       # {"ok":true,...}
curl -s -H "Authorization: Bearer local-verify-token" http://127.0.0.1:4010/v1/today
```

Call the endpoint you changed and read the body, not only the status. Without a token, every `/v1` endpoint except `POST /v1/auth/apple` must return 401. The shared token always acts as `API_TOKEN_USER_ID`, and the server ignores any `userId` in the request.

When finished with every section, stop the API, run `"$PGBIN/pg_ctl" -D "$PGTMP/data" stop -m fast`, and delete the `$PGTMP` folder.

## Web

From `web/`:

```bash
npm ci
npm test
npm run build
VITE_API_URL=http://127.0.0.1:4010 VITE_API_TOKEN=local-verify-token VITE_USER_ID=user_1 \
  npm run dev -- --host 127.0.0.1 --port 5173 --strictPort
```

With the backend above running, open `http://127.0.0.1:5173`. The API accepts only that exact address, so `localhost` will not work. Check that Today shows the seeded score, then look at the screen you changed. Vite puts the token into the bundle, so use only the local one.

## iOS

CI does not build or test the iOS app, so these runs are the only check. Run the commands from the repository root.

Use a new simulator. An existing one can hold a real sign-in, and the app syncs as soon as it opens. Use the example secrets too. If the `cmp` line reports a difference, `Secrets.swift` is someone's real file: leave it alone and work in a fresh worktree.

```bash
[ -e ios/ReadinessCoach/Secrets.swift ] || cp ios/Secrets.example.swift ios/ReadinessCoach/Secrets.swift
cmp -s ios/Secrets.example.swift ios/ReadinessCoach/Secrets.swift || echo "STOP: Secrets.swift is not the example"
SIM="$(xcrun simctl create "Readiness Verify" "iPhone 17 Pro")"; echo "$SIM"     # or another installed device type
xcodebuild test -quiet -project ios/ReadinessCoach.xcodeproj -scheme ReadinessCoach \
  -configuration Debug -sdk iphonesimulator -destination "id=$SIM" \
  -derivedDataPath /tmp/readiness-verify CODE_SIGN_IDENTITY=-
```

Keep ad-hoc signing on: the sync tests use the Keychain.

To use the app, set its address before the first launch, because the built-in one is the live server:

```bash
APP=com.readinesscoach.ReadinessCoach
xcrun simctl boot "$SIM" 2>/dev/null; xcrun simctl bootstatus "$SIM"
xcrun simctl install "$SIM" /tmp/readiness-verify/Build/Products/Debug-iphonesimulator/ReadinessCoach.app
xcrun simctl spawn "$SIM" defaults write $APP apiBaseURL http://127.0.0.1:4010
xcrun simctl spawn "$SIM" defaults write $APP userId user_1
```

Open the app. In onboarding, expand Advanced, check the address, and enter `local-verify-token`. Tap "Allow Health access" and answer the sheet either way, then tap "Start & sync". Today must show the same score as the seeded backend. Do not set `hasCompletedOnboarding` to skip this: the screen then closes after the first character of the token.

- If an API response changed, go through the affected screens against this backend. The fixture server returns canned responses and cannot show a mismatch.
- For screen changes, use the fixture server, which needs no database. [ios/Fixtures/README.md](../../../ios/Fixtures/README.md) describes the settings; apply them while the app is closed. Check light and dark, a large text size, and the `empty`, `error` and `lowconf` scenarios.

```bash
FIXTURE_SCENARIO=normal node ios/Fixtures/server.mjs    # http://127.0.0.1:8787
```

Stop the running app before installing a new build, or you will be looking at the old one. HealthKit reads need a signed build on a real iPhone. When finished, run `xcrun simctl delete "$SIM"`.

## Report

Say what you ran and what you saw, and name anything left unchecked, such as HealthKit on a device. Merging to `main` deploys the backend once CI passes, so finish verifying before the merge.
