# Readiness Coach

An iPhone app and API that turn Apple Health data into one training decision a day.

Read before changing:

- scoring, coaching, or what a screen says: [docs/PRODUCT.md](docs/PRODUCT.md)
- anything on screen: [docs/DESIGN.md](docs/DESIGN.md)
- sign-in, health data, the coach, logging or configuration: [docs/SECURITY.md](docs/SECURITY.md)

These say what must stay true. If one disagrees with the code, find out which is wrong and fix it in the same change.

To test a change, follow [the verify skill](.claude/skills/verify/SKILL.md).

- Merging to `main` deploys the API to Vercel. Database migrations are run by hand first; see [the deployment guide](docs/vercel-deploy.md).
- Never print or commit `ios/ReadinessCoach/Secrets.swift` or a `.env` file.
- This repository is public. Use sample health data in tests, screenshots and issues.
