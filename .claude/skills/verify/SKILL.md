---
name: verify
description: Check that a Readiness Coach change works in the backend, web dashboard or iOS app. Use after changing code in backend/, web/ or ios/, before opening or updating a pull request, or when asked to run or test the app.
---

# Verify Readiness Coach

Run the sections for the parts you changed. If the shape of an API response changed, run all three. The checks in different sections do not depend on each other, so run them at the same time.

Never use the production database or a real API token. Never print `ios/ReadinessCoach/Secrets.swift`. It is gitignored and can hold a real token.

## Backend

Needs Node 22 or later and PostgreSQL 16. Start a throwaway database, because the integration tests empty their tables. `PGBIN` is the folder that holds `initdb`.

```bash
PGBIN="$(dirname "$(command -v initdb || echo ~/.local/pgsql/bin/initdb)")"
PGTMP="$(mktemp -d /tmp/rcpg.XXXX)"; echo "$PGTMP"
"$PGBIN/initdb" -D "$PGTMP/data" -U postgres -A trust >/dev/null
"$PGBIN/pg_ctl" -D "$PGTMP/data" -l "$PGTMP/log" -w start \
  -o "-p 55432 -c listen_addresses=127.0.0.1 -k $PGTMP"
```

Checks, from `backend/`:

```bash
npm ci
npx tsc --noEmit
npm test
TEST_DATABASE_URL=postgresql://postgres@127.0.0.1:55432/readiness_coach_test npm run test:integration
```

Then call the real API with sample data:

```bash
export DATABASE_URL=postgresql://postgres@127.0.0.1:55432/readiness_coach_dev PORT=4010 \
  API_TOKEN=local-verify-token API_TOKEN_USER_ID=user_1 APPLE_BUNDLE_ID=com.example.local \
  SESSION_SECRET=local-verify-session-secret-0123456789
npx prisma migrate deploy && npm run seed:demo
npm run dev        # leave running; use another shell for the requests
```

```bash
curl -s http://127.0.0.1:4010/                       # {"ok":true,...}
curl -s -H "Authorization: Bearer local-verify-token" http://127.0.0.1:4010/v1/today
```

Call the endpoint you changed and read the body, not only the status. Without a token it must return 401. The shared token always acts as `API_TOKEN_USER_ID`, and the server ignores any `userId` in the request.

When finished, stop the API, run `"$PGBIN/pg_ctl" -D "$PGTMP/data" stop -m fast`, and delete the `$PGTMP` folder.

## Web

From `web/`:

```bash
npm ci
npm test
npm run build
VITE_API_URL=http://127.0.0.1:4010 VITE_API_TOKEN=local-verify-token VITE_USER_ID=user_1 npm run dev
```

Open the address Vite prints, with the backend above running, and look at the screen you changed. Vite puts the token into the bundle, so use only the local one.

## iOS

CI does not build or test the iOS app, so these runs are the only check. Pick an installed simulator from `xcrun simctl list devices available`.

```bash
[ -e ios/ReadinessCoach/Secrets.swift ] || cp ios/Secrets.example.swift ios/ReadinessCoach/Secrets.swift
xcodebuild test -quiet -project ios/ReadinessCoach.xcodeproj -scheme ReadinessCoach \
  -configuration Debug -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGN_IDENTITY=-
```

Keep ad-hoc signing on: the sync tests use the Keychain.

For screen changes, run the fixture server, which needs no database, and point the simulator app at it as [ios/Fixtures/README.md](../../../ios/Fixtures/README.md) describes:

```bash
FIXTURE_SCENARIO=normal node ios/Fixtures/server.mjs    # http://127.0.0.1:8787
```

Stop the running app before installing the new build, or you will be looking at the old one. Check the changed screen in light and dark, at a large text size, and with the `empty`, `error` and `lowconf` scenarios. HealthKit reads need a signed build on a real iPhone.

## Report

Say what you ran and what you saw, and name anything left unchecked, such as HealthKit on a device. Merging to `main` deploys the backend once CI passes, so finish verifying before the merge.
