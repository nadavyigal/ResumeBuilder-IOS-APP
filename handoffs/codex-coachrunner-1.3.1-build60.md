# Codex handoff: CoachRunner 1.3.1 build 60, fix and ship

Repo: `/Users/nadavyigal/Developer/IOS RunSmart light /IOS RunSmart app` (GitHub `nadavyigal/IOS-runsmart-light-app-`).
App: CoachRunner, bundle `com.runsmart.lite`, marketing version 1.3.1. Latest TestFlight build is 59 (main `24869ee`, PR #332).
Written 2026-12-14 from a Claude investigation. Verify every file and line number against `origin/main` before editing; line numbers are from `24869ee`.

## Objective

Make one release candidate, 1.3.1 (60), that fixes the four release-blocking bugs below, passes the full unit suite, and is ready for the founder to upload and submit to App Store Connect. Do not start any new feature work.

## Rules

- Read `AGENTS.md`, `CLAUDE.md`, `tasks/lessons.md`, `tasks/progress.md` first.
- Create ONE fresh worktree from `origin/main`, branch `codex/1.3.1-60-release-fixes`. Do not reuse any of the ~50 existing worktrees.
- One commit per fix, in the order below. One PR for all four fixes. A separate release PR for the build bump (step 6), or the same PR if CI allows; say which.
- `@Observable` + `@MainActor`, no new dependencies, no migrations, no Edge Function deploys. If a fix seems to need a migration or deploy, stop and write it in the NOT done list.
- No unrelated changes. If a fix spreads to more than 3 unexpected files, stop and report.
- Every fix gets a regression test in `IOS RunSmart appTests/`.
- Copy rules: no em dashes, plain short sentences, user-facing brand is "CoachRunner". Do not rename internal types, keys, URL schemes (`runsmart://`), `source_provider = 'runsmart_ios'` or the bundle id.
- Never merge, never upload to App Store Connect, never submit. The founder does that.

## Fix 1 (blocker): run history ignores server runs

Symptom: athletes do not see their past runs on the phone. Runs saved on another phone, or before a reinstall or account switch, exist in the Supabase `runs` table but never appear. Reproduced on build 57: an iPhone 17 run was on the server, and the same account on an iPhone 13 still showed only the Dec 8 run. Tracked in issue #331.

Root cause: `IOS RunSmart app/Services/Supabase/SupabaseRunSmartServices.swift`, `storedAndGarminRuns(garminLimit:)` (around line 785) builds history from `store.visibleRuns(store.loadRuns())` (local, per account since PR #328) plus Garmin. It never reads `runs` from Supabase. `recentRuns`, `analyticsRuns` and `recordedRun(forReportRunID:)` all go through it.

Do:
1. Add an owner-only server read of `runs` for `currentUserID` (filter explicitly by the user column, and rely on RLS too), last 365 days, ordered by start time desc, a sensible cap (for example 500). Find the existing column names from `DBRunInsert` and the upsert paths in the same file (`upsertCompletedRunIfPossible`, `upsertHealthKitRuns`).
2. Map rows to `RecordedRun`. Use the existing source mapping so a `runsmart_ios` row maps to `.runSmart` with `id` = `source_activity_id` UUID, so it dedupes with the local copy.
3. Merge into `storedAndGarminRuns` inside `store.withAccountPinned`. Local wins over server for the same key. Let `ActivityConsolidationService` handle Garmin and Health duplicates as today. Respect `store.isRunHidden` and locally deleted runs (do not resurrect a run the user removed; check how `removeRun` and hidden runs are tracked).
4. Persist the fetched rows into the local store for the pinned account, or cache them, so history works offline after the first fetch. Never write rows into a different account than the one pinned at the start of the call (PR #328 / #329 / #332 rules).
5. Fetch failure or offline: return local plus Garmin as today, no error UI change.
6. Tests: server-only run appears; same run local and server shows once; hidden or removed run stays hidden; account switch mid-fetch writes nothing into the new account; fetch error falls back to local.
7. Check that Report totals, Profile totals and Today "last run" use the same path, so totals include server runs.

## Fix 2 (blocker): shared posts and videos say "RUN SMART"

`IOS RunSmart app/Features/Sharing/RunSharePosterRenderer.swift` lines ~281-285 draw the wordmark as the text "RUN" plus "SMART" (lime). `RunShareMediaRenderer.swift` reuses `RunSharePosterRenderer.draw`, so the video is wrong too.

Do:
1. Replace the wordmark with "CoachRunner" using the app name constant `RunSmartBrand.appName`, in the current brand style (see `RunSmartWordmark` in `DesignSystem/RunSmartBrand.swift` and the `LaunchMarkLight` asset, which shows the CR mark and "CoachRunner"). Keep the `RunSmartLogoMark` "CR" tile. Check the accent color used in the poster matches the current CoachRunner palette, not the old lime, and fix it only if it is old RunSmart lime.
2. Make sure the text fits at Story (1080x1920), Feed (1080x1350) and Video sizes without overlapping the stats.
3. Search the whole share flow (`Features/Sharing/*`, `Features/Activity/ShareRunView.swift`, `ProgressShareCard.swift`, share text in `RunShareSnapshot.swift` around line 64) and every image asset used in shares for any remaining "RunSmart" or "RUN SMART" the user can see. Also check the Live Activity extension display name and lock-screen text ("Run from CoachRunner").
4. Test: render each format in a unit test and assert the drawn strings no longer include "SMART"; save PNGs of story, feed and a video frame to `docs/qa/releases/1.3.1-60/` for the founder to look at.

## Fix 3 (blocker): workout titles round the distance

`IOS RunSmart app/Services/Supabase/TrainingPlanRepository.swift` lines ~1858-1863 format titles with `%.0f km` ("Easy 4 km" for a 3.5 km workout), while line ~1799 formats the chip with `%.1f km`. Athlete saw Dec 19 "Easy 4 km" with a 3.5 km target, Dec 21 "Tempo 4 km" for 3.5, Dec 24 "Long Run 4 km" for 4.5.

Do: one shared formatter. Whole numbers show without decimals ("Easy 4 km"), others with one decimal ("Easy 3.5 km"), using the user's locale decimal separator. Tests for 3, 3.5, 4, 4.5, 10 km in list and detail titles.

## Fix 4 (blocker if Health is advertised): Apple Health export

Build 57 test: Profile showed HealthKit "Disconnected" with "Allow Health access to sync workouts". In Health Access, Workouts was not among the write choices; energy, distance and route writes were off. A recorded run did not appear in Apple Health.

Do:
1. Investigate first (systematic debugging): find the HealthKit authorization request and confirm `HKObjectType.workoutType()` is in the share (write) set, along with distance, energy and `HKSeriesType.workoutRoute()`. Confirm the entitlement and `NSHealthUpdateUsageDescription` exist. Confirm the save-after-run path writes the workout when authorized, and how "Disconnected" is computed (read vs write status).
2. Fix the root cause. If the cause is outside the app (user denied in Settings), make the Profile row say so plainly and open Health settings.
3. Tests for the authorization type sets and the status mapping. Write in the report exactly what needs a physical device to confirm.

## Not in scope (1.3.2)

- "Redraft with AI" still shows a deleted draft.
- Week numbering differs between Today ("Week 1 of 11") and Weekly Review (calendar weeks).
- PR #272 (C7.9 goal-change warning).
List them in the PR body under "Known issues, next release".

## Step 5: verify

- Full unit suite on the simulator used by recent runs (iPhone Air, iOS 26.5). Report pass/skip/fail counts. Avoid the iOS 26.3.1 simulator (XCTest host crash) and do not trust iPhone 17 simulator screenshots (bad frames); use iPhone SE or Air for screenshots.
- Build and launch the app on the simulator in demo mode, open Report and a run share, take screenshots into `docs/qa/releases/1.3.1-60/`.
- Run an independent code review of the diff (second model if available). Fix all P0/P1 findings.

## Step 6: release candidate 1.3.1 (60)

- Bump `CURRENT_PROJECT_VERSION` to 60 in all six build configurations (app and Live Activity extension). Keep `MARKETING_VERSION` 1.3.1. Follow the last release commit pattern (`2ee3cba`, `f45a6a9`).
- Archive and export a signed IPA with `ExportOptionsAppStore.plist`. Uploading needs the founder (no ASC credential on this machine). Report the IPA path.
- Draft "What to Test" (TestFlight) and "What's New" (App Store) text, short and plain:
  - Your past runs now show on every iPhone you sign in to.
  - Shared run images and videos show CoachRunner.
  - Workout titles show the exact distance.
  - Apple Health export fixed (only if fix 4 is verified).
- Recommend closing PR #330 (build 58) as superseded. Do not close it yourself.

## Step 7: founder device test script (write it into the PR body)

Do on iPhone 13 and iPhone 17 with build 60, same athlete account on both:
1. Open Report on the iPhone 13. The Dec 12 run recorded on the iPhone 17 (about 9.2 km) is listed once. Totals include it.
2. Sign out, sign in as a second account. The first account's runs do not appear. Sign back in; they return.
3. Share a run as Story, Feed and Video. No "RunSmart" anywhere.
4. Plan, Weekly, Dec 19: title and chip both say 3.5 km.
5. Record a short outdoor run with Health allowed. It appears in Apple Health, Workouts, as CoachRunner. It appears once in Report.
6. Coach account: open the athlete, see the published plan and the new run.
If all six pass: founder uploads the IPA in Transporter, adds the build to 1.3.1 in App Store Connect, enters the listing from `fastlane/metadata` and the screenshots from PRs #326/#327, and submits.

## Step 8: wrap up

- Update `tasks/progress.md` (six one-line fields), `tasks/todo.md`, `tasks/lessons.md` (lesson: history must read the server, not only local storage).
- Push the branch, open the PR, report `git status --short --branch` and `git log --oneline @{u}..`.
- Final report: what was done per fix with files and line ranges, test counts, screenshot paths, IPA path, and an explicit NOT done list.
