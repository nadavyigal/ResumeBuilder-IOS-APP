# Current Product State: Resumely for iPhone

**Version:** 1.6.3 (build 44)
**Status:** Live on the App Store since 2026-12-03
**Date:** 2026-12-25 (App Store lookup and code on `main`)

Who it is for and what it may promise: `PRODUCT.md`. How it looks: `DESIGN.md`.

---

## What the App Does

Upload a resume (PDF or Word), add a job as text or a link, see the Resumely Match Score and the gaps, apply the edits you agree with, pick a template, and export a PDF. The Match Score is an estimate of fit, not an employer's score.

---

## The 5 Tabs

Defined in `Core/DesignSystem/Components/ResumlyTabBar.swift`.

| Tab | What it does | Code |
|---|---|---|
| Home | Upload a resume, add a job, check the fit, see the diagnosis, switch language | `Features/V2/Home/`, `Fit/`, `Diagnosis/` |
| Résumé | The tailored resume: review and edit sections, cover letter, preview, export | `Features/V2/Improve/`, `History/`, `Preview/` |
| Design | Choose a template and apply it to the resume | `Features/V2/Design/` |
| Tools | Extra reports for a job, saved to the account | `Features/V2/Expert/` |
| Me | Account, plan, saved applications | `Features/V2/Profile/`, `Features/Track/` |

---

## Languages

English and Hebrew. Hebrew screens and resumes run right to left (`Core/Localization/`).

---

## Auth & Accounts

- Sign in with Apple, and email with password
- A first check works without an account where the endpoint allows it
- The session token is kept in Keychain (`KeychainStore.swift`)

---

## AI / API

- The backend is the Resumely web app, a separate Next.js repo
- The API address comes from the `API_BASE_URL` Info.plist key
- Every endpoint is listed in `Core/API/Endpoints.swift`

---

## Payments

- The Match Score is free. Only PDF exports are paid.
- Each account gets 3 free PDF exports, then can buy a 5-pack, a 14-pack or a monthly plan.
- Purchases use StoreKit 2 (`Core/Payments/StoreKitManager.swift`). The server checks each one before it grants exports.
- The paywall is `Features/V2/Paywall/ExportPaywallSheet.swift`. It shows Apple's price.
