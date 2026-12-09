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

## Install with Sideloadly (no Xcode rebuilds)

With a free Apple ID, apps installed from Xcode stop opening after 7 days.
Sideloadly re-signs a prebuilt `.ipa` instead, and can refresh it
automatically, so you only need a new build when the code changes.

### Get the IPA

The **iOS IPA** GitHub Actions workflow builds an unsigned
`ReadinessCoach.ipa` on every push to `main` that touches `ios/`. To build
one on demand, open **Actions → iOS IPA → Run workflow**. Download the
`ReadinessCoach-<version>-<sha>` artifact from the run and unzip it to get
`ReadinessCoach.ipa`. Artifacts are kept for 30 days.

The CI build uses the empty `Secrets.example.swift`, so it contains no API
token. Enter the token in the app under **Connect → Advanced**.

### First install

1. Install [Sideloadly](https://sideloadly.io) on your Mac or PC and connect
   the iPhone with a cable. Trust the computer on the phone.
2. Drag `ReadinessCoach.ipa` into Sideloadly and sign in with your Apple ID.
3. Under **Advanced options**, keep the original bundle ID
   (`com.readinesscoach.ReadinessCoach`). Changing it creates a separate app
   that loses your saved token and settings.
4. Click **Start**. On the iPhone, open **Settings → General → VPN & Device
   Management**, then trust your Apple ID's developer profile.
5. If you haven't already, turn on **Settings → Privacy & Security →
   Developer Mode** and restart when asked.
6. Open the app, connect to the API, and check that the Health permission
   prompt appears.

### Keep it from expiring

Free signatures last 7 days. To refresh automatically:

1. With the phone connected by cable, turn on Wi‑Fi sync. On a Mac, select the
   iPhone in Finder and check **Show this iPhone when on Wi‑Fi**. On Windows,
   open the iPhone in iTunes, go to **Summary**, and check **Sync with this
   iPhone over Wi‑Fi**.
2. Right-click the app in Sideloadly's log or app list and enable
   **automatic refresh**. Keep Sideloadly's background daemon running.
3. The computer has to be on and on the same Wi‑Fi as the phone at least once
   every few days.

To update, install the new `.ipa` over the old one with the same Apple ID and
bundle ID. HealthKit permissions, settings, and the Keychain token survive
both updates and refreshes.

Free Apple IDs allow 3 sideloaded apps at a time and 10 new app IDs per 7 days.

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
GitHub CI runs the backend and web checks and builds the sideloadable IPA.
Run iOS tests locally.

## Verify a changed build

1. Stop the running app before installing and launching a changed build.
2. Use the [fixture API](Fixtures/README.md) for simulator checks. Open all four
   tabs, History, Settings, and Coach. Switch Light and Dark appearance and
   check large Dynamic Type.
3. On a signed iPhone with Health data, grant read permissions and run Sync.
   Check the sync summary and confirm that Today refreshes.
4. Open Coach and verify that its reply respects the locked decision. With
   missing data, check that Today surfaces reduced confidence.
