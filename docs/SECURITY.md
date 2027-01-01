# Threat model

This is a personal app: one owner's health data, one API on the public internet. Judge a risk by what an attacker in this setup could really do.

## What we protect

- Health samples, scores and coach questions
- Session and API tokens, the database, and paid model keys

## Who we defend against

| Threat | Defence that must stay |
| --- | --- |
| Someone on the internet calls the API | Every `/v1` data route needs a session or the API token |
| A caller asks for another user's data | On data routes the user comes from the token, and a user id sent by the client is ignored. Apple sign-in is the exception: with the shared API token it can link an existing account that has no Apple sign-in yet |
| Another website reads the API from a browser | CORS allows no other site by default, so the browser hides the reply. It does not block the request; the token does |
| Floods and huge uploads | Rate limit and body-size limits. On Vercel the rate limit counts per running instance, so it slows abuse but does not cap spending. The app reads a body only after the rate limit and, on data routes, the sign-in check. It allows 50 MB on `/v1/sync` and 256 KB elsewhere. Vercel's default limit refuses requests over 4.5 MB first |
| A question talks the coach out of the decision | On Maintain and Recover days, `lockGuard.ts` checks each chat answer and each part of a newly written daily note. If its classifier is unsure or unavailable, a keyword check decides, and it can miss things: "Go cycling for 45 minutes" passes in a chat answer, or in a note's reasons, on a Recover day. On a Maintain day it reads effort figures, so "RPE 7, then go a little harder on the last set" passes too. A Recover note's training advice and the line under it are always fixed wording |
| A lost or backed-up phone | The token is in the Keychain. The saved copy of data is encrypted while locked and left out of backups |
| Details leak through errors or caches | Server errors are generic, and signed-in `/v1` reads are `private, no-store` |

## Accepted risks

- The shared API token works until it is changed. It reads and writes one fixed user's data, and can also claim an unlinked account during Apple sign-in, so treat it as a master key.
- Anyone with an Apple account can sign in and get their own empty account.
- Health data goes to the configured model provider in two cases: with each coach question, and automatically when Today first creates a day's note, which sends that day's scores, their drivers and baselines. If `TYPESAFE_API_KEY` is set, the coach's answers and daily notes on Maintain and Recover days, which can contain health data, also go to the TypeSafe classifier.

## Rules

- Model and classifier keys stay on the backend, never in the app or the web build.
- The web dashboard's `VITE_API_TOKEN` ends up in its public JavaScript. Run the dashboard locally only. To host it, first move the token behind a server so the browser never receives it.
- Do not log health values, coach text or tokens.
- Integration tests clear their database, so its name must end in `_test`. Never point them at the live one.
- Ask the owner before changing sign-in, adding a service that receives health data, or running a migration that deletes data.
