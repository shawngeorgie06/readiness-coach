# Readiness Coach — iOS app

The SwiftUI app supports iOS 17 and later. It reads HealthKit data,
syncs it to the API, and shows the daily readiness decision and coaching.

## Requirements

- **macOS with Xcode 16 or newer** (the project uses file-system-synchronized
  groups, `objectVersion = 77`). If you have an older Xcode, regenerate the
  project with XcodeGen — see below.
- A physical iPhone with Apple Watch data in Health for end-to-end sync testing.
  Use the [fixture API](Fixtures/README.md) for simulator UI testing.
- The backend running and reachable from the device, with a private
  `API_TOKEN`.

## Open & run

```bash
open ios/ReadinessCoach.xcodeproj
```

1. Select the `ReadinessCoach` target → Signing & Capabilities → set your
   **Team** (the project ships with an empty team and automatic signing).
2. Copy `ios/Secrets.example.swift` to `ReadinessCoach/Secrets.swift` and optionally
   paste your API token to pre-fill onboarding (`Secrets.swift` is gitignored).
3. Open `Secrets.swift` only on your machine — never commit a real token.
   HealthKit is already declared in `ReadinessCoach.entitlements`.
4. Choose your connected iPhone as the run destination and Run (⌘R).
5. On first launch, open **Advanced** under **Connect**.
   - Enter the **API URL** (for example, `http://<your-mac-lan-ip>:4000`), the
     backend’s **API token**, and the **User ID** bound to that token.
   - Tap **Allow Health access** and grant read permissions.
   - Tap **Start & sync** to run the first sync and load Today.

> For a device to reach a locally-running backend, use your Mac's LAN IP (not
> `localhost`) and make sure both are on the same network. Plain HTTP to a LAN
> IP works in development; for anything outside your LAN, front the API with
> HTTPS.
>
> For the hosted API URL, see the [Vercel deployment guide](../docs/vercel-deploy.md).

## Regenerate the project (optional / older Xcode)

```bash
brew install xcodegen
cd ios && xcodegen generate && open ReadinessCoach.xcodeproj
```

`project.yml` is the source of truth for that path.

## Structure

```
ReadinessCoach/
  ReadinessCoachApp.swift      App entry; injects AppSettings + SyncService
  Models/DTOs.swift            Codable types matching the API contract
  Networking/APIClient.swift   Async bearer-auth client for /v1/*
  Settings/AppSettings.swift   Persisted URL/token/userId + lastSyncAt
  Services/HealthKitService.swift  Read HK samples → sync payload (read-only)
  Services/SyncService.swift   Sync + Today refresh, observable state
  Views/                       Onboarding, Today, Sleep, Train, Body, Ask, Settings
```

## Navigation and appearance

- **Today** shows the readiness decision, a four-week chart, scoring drivers,
  and the plan. Tap the chart’s **History** link for past scores. Tap the
  profile button for **Settings**.
- Tap a driver or the readiness sticker to open Coach with that context.
  **Score breakdown** shows the inputs behind the score.
- **Recovery**, **Sleep**, and **Train** have dedicated tabs for metrics and
  trends.

The Poster theme follows the iPhone’s **Settings → Display & Brightness →
Appearance**. See the [Poster design references](../docs/design/poster/README.md).

## Unit tests

The shared `ReadinessCoach` scheme includes the app-hosted `ReadinessCoachTests`
target. Select an installed iPhone simulator in Xcode and use Product → Test
(⌘U), or run from the repository root:

```bash
xcodebuild -project ios/ReadinessCoach.xcodeproj \
  -scheme ReadinessCoach -configuration Debug -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' \
  CODE_SIGN_IDENTITY=- test
```

Replace the destination with an installed iPhone simulator. Keep ad-hoc signing
enabled because the sync tests use the Keychain. The test host skips live
HealthKit, network, and notification startup. The suite needs no backend.
GitHub CI runs the backend and web checks. Run iOS tests locally.

## Verify a changed build

1. Stop the running app before installing and launching a changed build.
2. Use the [fixture API](Fixtures/README.md) for simulator checks. Open all four
   tabs, History, Settings, and Coach. Switch Light and Dark appearance and
   check large Dynamic Type.
3. On a signed iPhone with Health data, grant read permissions and run Sync.
   Check the sync summary and confirm that Today refreshes.
4. Open Coach and verify that its reply respects the locked decision. With
   missing data, check that Today surfaces reduced confidence.
