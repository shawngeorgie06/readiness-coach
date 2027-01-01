---
name: verify
description: Check that a Readiness Coach change works in the backend, web dashboard or iOS app. Use after changing code in backend/, web/ or ios/, before opening or updating a pull request, or when asked to run or test the app.
---

# Verify Readiness Coach

Run the sections for the parts you changed. If the shape of an API response changed, run all three. The tests and builds in different sections can run at the same time. Opening the dashboard or the iOS app needs the sample API from the Backend section running first.

Never use the production database or a real API token. Never print `ios/ReadinessCoach/Secrets.swift`. It is gitignored and can hold a real token.

## Backend

Needs Node 22 or later and PostgreSQL 16. Run everything in one shell session, or set the variables again in each new one, using the `PGTMP` folder printed below.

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

Then call the real API with sample data. The token is different on every run, so an old server left on the port answers 401 instead of passing for the new one:

```bash
export DATABASE_URL="postgresql://postgres@localhost/readiness_coach_dev?host=$PGTMP" PORT=4010 \
  API_TOKEN="local-verify-${PGTMP##*.}" API_TOKEN_USER_ID=user_1 APPLE_BUNDLE_ID=com.example.local \
  SESSION_SECRET="$(openssl rand -hex 32)" CORS_ORIGIN=http://127.0.0.1:5173
npx prisma migrate deploy && npm run seed:demo
echo "$API_TOKEN"; npm run dev        # leave running; use another shell for the requests
```

Wait until this server prints `readiness-coach API on :4010`. If it reports `EADDRINUSE` instead, another process owns the port. Stop that one if it is yours, or use another `PORT` here and in the sections below. Then:

```bash
TOKEN="local-verify-${PGTMP##*.}"
curl -s http://127.0.0.1:4010/                       # {"ok":true,...}
curl -sf -H "Authorization: Bearer $TOKEN" http://127.0.0.1:4010/v1/today
```

Call the endpoint you changed and read the body, not only the status. Without a token, every `/v1` endpoint except `POST /v1/auth/apple` must return 401. The shared token always acts as `API_TOKEN_USER_ID`, and the server ignores any `userId` in the request.

When finished with every section, stop the API, run `"$PGBIN/pg_ctl" -D "$PGTMP/data" stop -m fast`, and delete the `$PGTMP` folder.

## Web

From `web/`:

```bash
export VITE_API_URL=http://127.0.0.1:4010 VITE_API_TOKEN="local-verify-${PGTMP##*.}" VITE_USER_ID=user_1
npm ci
npm test
npm run build
npm run dev -- --host 127.0.0.1 --port 5173 --strictPort
```

With the backend above running, open `http://127.0.0.1:5173`. The API accepts only that exact address, so `localhost` will not work. Check that Today shows the seeded score, then look at the screen you changed. Vite puts the token into the bundle. The `export` comes first so that the build uses the sample token and not one from `.env.local`.

## iOS

CI does not run the iOS tests. It only builds the sideloadable IPA, and mostly after a merge to `main`, so these runs are the only check before merging. Run the commands from the repository root.

Use a new simulator. An existing one can hold a real sign-in, and the app syncs as soon as it opens. Use the example secrets too. If this prints STOP, it has built nothing: `Secrets.swift` is someone's real file, so leave it alone and work in a fresh worktree.

```bash
[ -e ios/ReadinessCoach/Secrets.swift ] || cp ios/Secrets.example.swift ios/ReadinessCoach/Secrets.swift
if ! cmp -s ios/Secrets.example.swift ios/ReadinessCoach/Secrets.swift; then
  echo "STOP: Secrets.swift is not the example"
elif SIM="$(xcrun simctl create "Readiness Verify" "iPhone 17 Pro")"; then     # or another installed device type
  DERIVED="$(mktemp -d /tmp/readiness-verify.XXXX)"; echo "$SIM $DERIVED"     # new each time, so no old build is used
  xcodebuild test -quiet -project ios/ReadinessCoach.xcodeproj -scheme ReadinessCoach \
    -configuration Debug -sdk iphonesimulator -destination "id=$SIM" \
    -derivedDataPath "$DERIVED" CODE_SIGN_IDENTITY=-
fi
```

Keep ad-hoc signing on: the sync tests use the Keychain.

To use the app, set its address before the first launch, because the built-in one is the live server. In a new shell, set `SIM` and `DERIVED` to the printed values first:

```bash
APP=com.readinesscoach.ReadinessCoach
xcrun simctl boot "$SIM" 2>/dev/null; xcrun simctl bootstatus "$SIM"
xcrun simctl install "$SIM" "$DERIVED/Build/Products/Debug-iphonesimulator/ReadinessCoach.app"
xcrun simctl spawn "$SIM" defaults write $APP apiBaseURL http://127.0.0.1:4010
xcrun simctl spawn "$SIM" defaults write $APP userId user_1
```

Open the app. In onboarding, expand Advanced, check the address, and enter the token that the Backend section printed. Tap "Allow Health access" and answer the sheet either way, then tap "Start & sync". Today must show the same score as the seeded backend. Do not set `hasCompletedOnboarding` to skip this: the screen then closes after the first character of the token.

- If an API response changed, go through the affected screens against this backend. The fixture server returns canned responses and cannot show a mismatch.
- For screen changes, use the fixture server, which needs no database and accepts any token. Go through onboarding first, then point the app at it with the commands below. Do not copy the ones in [ios/Fixtures/README.md](../../../ios/Fixtures/README.md): they write to `booted`, which can be someone else's simulator. Check light and dark, a large text size, and the `empty`, `error` and `lowconf` scenarios.

```bash
FIXTURE_PORT=8787 FIXTURE_SCENARIO=normal node ios/Fixtures/server.mjs    # leave running
```

Go on only if it prints `fixture API on http://127.0.0.1:8787` with the scenario you chose. If it stops with `EADDRINUSE`, an older server owns the port and would answer with its own scenario. Stop that one if it is yours, or use another port here and below.

```bash
APP=com.readinesscoach.ReadinessCoach      # in a new shell, set SIM to the printed id as well
xcrun simctl terminate "$SIM" $APP
xcrun simctl spawn "$SIM" defaults write $APP apiBaseURL http://127.0.0.1:8787
xcrun simctl spawn "$SIM" defaults write $APP userId fixture-user
xcrun simctl launch "$SIM" $APP
```

Stop the running app before installing a new build, or you will be looking at the old one. HealthKit reads need a signed build on a real iPhone. When finished, run `xcrun simctl delete "$SIM"` and delete the `$DERIVED` folder.

## Report

Say what you ran and what you saw, and name anything left unchecked, such as HealthKit on a device. Merging to `main` deploys the backend once CI passes, so finish verifying before the merge.
