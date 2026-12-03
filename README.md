# Readiness Coach

Readiness Coach turns Apple Watch and HealthKit data into a daily Push,
Maintain, or Recover decision. The API computes the score from sleep,
recovery, and training load. Ask Coach explains the locked decision and
answers follow-up questions.

## iPhone app

- **Today** shows readiness, four weeks of readiness and sleep, and the
  scoring drivers behind the decision. Open **History** from the chart
  or **Settings** from the profile button.
- **Recovery**, **Sleep**, and **Train** show the underlying metrics and
  trends.
- The Poster theme follows the iPhone's **Settings → Display & Brightness →
  Appearance**, with cream Light and charcoal Dark palettes.

The app uses SwiftUI and supports iOS 17 and later. See the
[iOS build and test guide](ios/README.md) and the
[Poster design references](docs/design/poster/README.md).

## API and data

The TypeScript and Express API uses PostgreSQL through Prisma. It syncs
HealthKit data by sample ID and recomputes affected readiness history after
late uploads. The hosted API uses Vercel and Neon. See the
[deployment and migration guide](docs/vercel-deploy.md) and the
[backend API guide](backend/README.md).

The [Vite and React dashboard](web/README.md) can run locally with development
credentials.

## Run the backend locally

From the repository root:

```bash
docker compose up -d
cd backend
cp .env.example .env
npm ci
npx prisma migrate dev
npm run dev
```

Run backend unit tests with `npm test` from `backend`. The
[backend guide](backend/README.md) covers the PostgreSQL integration suite.
