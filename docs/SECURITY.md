# Threat model

This is a personal app: one owner's health data, one API on the public internet. Judge a risk by what an attacker in this setup could really do.

## What we protect

- Health samples, scores and coach questions
- Session and API tokens, the database, and paid model keys

## Who we defend against

| Threat | Defence that must stay |
| --- | --- |
| Someone on the internet calls the API | Every `/v1` data route needs a session or the API token |
| A caller asks for another user's data | The user comes from the token. A user id sent by the client is ignored |
| Another website uses the API from a browser | CORS denies by default |
| Floods and huge uploads | Rate limit and body-size limits. On Vercel the limit counts per running instance, so it slows abuse but does not cap spending |
| A question talks the coach out of the decision | `lockGuard.ts` checks each answer, and doubt keeps the locked decision |
| A lost or backed-up phone | The token is in the Keychain. The saved copy of data is encrypted while locked and left out of backups |
| Details leak through errors or caches | Server errors are generic, and `/v1` reads are `private, no-store` |

## Accepted risks

- The shared API token works until it is changed, and always acts as one fixed user.
- Coach questions, with the health context they need, go to the configured model provider.

## Rules

- Model and classifier keys stay on the backend, never in the app or the web build.
- The web dashboard's `VITE_API_TOKEN` ends up in its public JavaScript. Run it locally or behind private access only.
- Do not log health values, coach text or tokens.
- Integration tests clear their database, so its name must end in `_test`. Never point them at the live one.
- Ask the owner before changing sign-in, adding a service that receives health data, or running a migration that deletes data.
