# 1.6.3 release plan

Written 2026-12-01, Israel time. Plan only. Nothing is archived, uploaded or submitted.

## What is live

- 1.6.2 (41) has been live since 2026-11-26.
- Build 41 is build 40's code (commit `6d38d59`, "bump to 1.6.1 (40)") plus one change: the `sb_publishable_` Supabase key. See `docs/qa/releases/1.6.2/store-install-checklist.md`.
- So everything merged to `main` after `6d38d59` is NOT in any store build.

## What 1.6.3 ships

1.6.3 is built from `main` (now `103fc9e`). It ships everything merged since `6d38d59`, not only W2-C and W2-D:

| PR | What users see |
|---|---|
| #239 | Nothing. Dead code removed |
| #240 | Deep link fix |
| #242 | Nothing. Funnel analytics events |
| #243 | iPhone SE paywall fits the screen |
| #248 W1 | Clearer buttons, accessible Home and tabs, sign-in Close, connection copy, score estimates, Me stats, Hebrew |
| #249 W2-A | Export paywall explains free downloads used up; offer must be chosen before Continue |
| #251 W2-D | Tabs renamed to Résumé and Tools; shorter Home intro; iPhone SE Home in one screen |
| #252 W2-C | Guests can browse the Design gallery before Optimize |
| #247 | Publishable key, already in build 41 |
| #244, #245, #241, #238, #237 | Docs and metadata only |

#246 (`delete_account` on the new secret key) is a server change. It is already deployed as v4 and needs no app build.

This is a bigger release than "W2-C and W2-D". QA must cover W1 and W2-A too.

## Before the build

1. Merge #250. It is docs only: the 1.6.2 checklist now requires a logged `200` refresh row and a separate 401 query. Checks pass.
2. Run the 1.6.2 phone checklist (`docs/qa/releases/1.6.2/store-install-checklist.md`). Still not done. It proves the key path before a new build depends on it.
3. Bump to `MARKETING_VERSION = 1.6.3`, `CURRENT_PROJECT_VERSION = 42` on a release branch.
4. Archive with the `sb_publishable_` key: on the founder's Mac with `Secrets.xcconfig`, or in Xcode Cloud with the key as its secret. Follow the release steps in #246. `Secrets.xcconfig` is gitignored.

## QA for 1.6.3 (simulator, then TestFlight on a phone)

- Fresh install, guest: Home in English and Hebrew, iPhone SE and iPhone 17, default and largest text size.
- Tab bar reads Résumé and Tools in both languages.
- Guest opens the Design gallery, picks a layout, returns Home, then the first Optimize preselects that layout.
- Export with free downloads used up: the W2-A paywall copy shows, Continue stays disabled until an offer is chosen.
- Sign in, optimize, export a PDF, sign out, delete account.
- Supabase `edge_logs`: build 42 refresh returns `200`, and no 401 rows for build 42.

### Build 43: Delete Account removes stored résumé files

Status: **Not run.** Test on an iPhone using TestFlight 1.6.3 (43). Use a disposable account and a synthetic résumé. Do not use or inspect real customer files.

1. Sign in, upload the synthetic résumé, and export a styled PDF. In Supabase Storage, confirm that at least one résumé upload exists for this test account. Record the exact bucket and object paths for the test upload and any server-stored exports or application files created by this run. A PDF saved only to the phone is not a server-stored export.
2. While still signed in, tap **Delete Account**. From an authorized admin view, confirm the test account is gone and every recorded Storage object is absent. Check only the test account's paths. Losing access from the signed-out app is not evidence of file removal.
3. Record the build, device, test date, and the account and Storage results separately. **Pass** only if the account and every confirmed object are gone. **Fail** if account deletion fails or any confirmed object remains. If no stored upload was confirmed before deletion, or Storage could not be checked afterward, mark Storage **Not verified**, not passed. Note any file type the run did not create as **Not exercised**.

If cleanup fails, use [draft PR #218](https://github.com/nadavyigal/ResumeBuilder-IOS-APP/pull/218) as the starting point. Resolve the [nested-file cleanup finding](https://github.com/nadavyigal/ResumeBuilder-IOS-APP/pull/218#discussion_r4408860876) before treating that fix as ready, then repeat this check on the deployed fix.

## App Store screenshots

The live set is unverified. The newest set in the repo is `dist/app-store-screenshots/app-store-v2/` (Oct 19). Whether it was uploaded can only be checked in App Store Connect.

Finding: the tab rename does NOT force a screenshot refresh. The v2 images are marketing cards from `Features/V2/Marketing/MarketingScreenshotView.swift`. They show no tab bar. That file has not changed since Oct 19, so the images still match the app.

| Slot | File | Shows tab bar | Still accurate after 1.6.3 |
|---|---|---|---|
| 1 | `01-tailor.png` | No | Yes |
| 2 | `02-blockers.png` | No | Yes |
| 3 | `03-ai-edits.png` | No | Yes |
| 4 | `04-templates.png` | No | Yes. Classic, Modern and Minimal still exist |
| 5 | `05-expert.png` | No | Likely. "Six expert tools" was not re-counted on 2026-12-01; check the Tools tab before upload |

Refresh is optional. A good reason to refresh: a slot showing the new Design gallery, which is W2-C's main change. The open PR #225 (App Store v3, bright screenshots) is another option. It needs a separate review.

Founder step: open App Store Connect, look at the live screenshots, and say if they are the v2 set or an older set. If older (v1 says "ATS score"), upload v2 with 1.6.3.

## Not in 1.6.3

- W2-B waits on live check L4 (free download count).
- Repeat-download copy waits on L5.
- Wave 3 is not started.

## Founder decisions

1. When to ship 1.6.3.
2. Whether to refresh screenshots now, and with which set.
3. Whether to revoke the old Resumely JWT secret now.
