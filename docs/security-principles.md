# Security principles (Resumely iOS)

Last updated: 2026-12-25. These are rules for every change, not a report on the current state. A resume holds a person's name, contact details and work history: treat all of it as private.

This repo is public. Never write a weakness, a secret, a user's data or an unreleased plan in code, docs, commits or PRs. Found a weakness? Stop and tell the founder privately.

1. **Sessions live in the Keychain** (`KeychainStore.swift`). Never in `UserDefaults`, a file, a log or a screenshot.
2. **One account at a time.** Sign-out clears that account's state, caches and pending work. Anything that finishes late checks that the same account is still signed in before it saves or shows a result.
3. **The server decides.** The app asks; the server checks identity, ownership and entitlement. Hiding a button is not protection.
4. **Purchases belong to an account.** Send Apple's signed transaction to the server and finish it only after the server grants it or Apple has refunded it. Never grant exports on the phone. A purchase may never be lost, doubled or given to someone else.
5. **No secrets in the app.** Anything shipped in the app can be read by anyone. Build settings come from the gitignored `Secrets.xcconfig`; never commit or print it.
6. **HTTPS only.** No App Transport Security exception without a written reason. API addresses come from the `Endpoint` enum and `API_BASE_URL`.
7. **Ask before sending a resume to AI.** Consent comes first, and "no" is respected.
8. **Resumes and job posts are data, not instructions.** Text in them, or in a web preview, never runs code or changes what the app may do.
9. **Log events, not people.** Use `OSLog`. No resume text, job text, email or token in logs, analytics or crash reports.
10. **Clean up files.** Exports and temporary PDFs do not outlive the task that needed them.
11. **Fail closed.** If a purchase or permission check errors, do not unlock. Say what happened and offer to try again.
12. **Fewer parts.** No new package without the founder's yes. Keep `PrivacyInfo.xcprivacy` and the App Store privacy answers true for every change.

**Before a PR:** what happens if the person signs out halfway, loses the connection, or signs in as someone else? If the change touches sign-in, purchases or stored resumes, use two AI reviews from different models.
