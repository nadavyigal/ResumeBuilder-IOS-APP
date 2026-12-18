# Codex prompt: ship Resumely iOS 1.6.3 (42)

Paste everything below the line into Codex, run from the repo root:
`/Users/nadavyigal/Developer/ResumeBuilder/ResumeBuilder IOS APP`

---

You are shipping Resumely iOS 1.6.3 (build 42) from `main` to the App Store. Repo: nadavyigal/ResumeBuilder-IOS-APP. Xcode project `ResumeBuilder IOS APP.xcodeproj`, scheme `ResumeBuilder IOS APP`. The App Store name is "Resume AI - CV Builder". 1.6.2 (41) is live since 2026-11-26.

## Rules (do not break)

- Never commit to main. Work on branch `release/1.6.3`.
- Stop and wait for my explicit "yes" at every GATE below. A yes covers only that gate.
- Never print, paste or log a secret or key. When you check a key, print only its first 15 characters.
- Do not add dependencies. Do not touch files outside the steps below.
- Short plain sentences in reports. No em dashes. Report times in Israel time.
- If a step fails, stop, say what failed with the exact output, and propose one fix.

## Step 0: read first

Read `CLAUDE.md`, `AGENTS.md`, `tasks/lessons.md`, `tasks/progress.md`, `docs/qa/releases/1.6.3/release-plan.md` and `docs/qa/releases/1.6.2/store-install-checklist.md`. Run `git fetch origin && git status --short --branch` and `gh pr list --state open`. Report what changed since the release plan was written (2026-12-01).

## Step 1: docs PRs

PR #250 (1.6.2 checklist fix) and PR #253 (1.6.3 release plan) are docs only. Check both are still mergeable and CI is green.

GATE 1: ask me "Merge #250 and #253?" On yes, merge both (squash is fine), then `git pull` main.

## Step 2: release branch and version bump

1. `git switch -c release/1.6.3 origin/main`.
2. In `ResumeBuilder IOS APP.xcodeproj/project.pbxproj` set every `MARKETING_VERSION = 1.6.2;` to `1.6.3;` and every `CURRENT_PROJECT_VERSION = 41;` to `42;`. Confirm with `grep -E "MARKETING_VERSION|CURRENT_PROJECT_VERSION" "ResumeBuilder IOS APP.xcodeproj/project.pbxproj" | sort | uniq -c`. No other values may change.
3. Build: `xcodebuild -project "ResumeBuilder IOS APP.xcodeproj" -scheme "ResumeBuilder IOS APP" -destination 'platform=iOS Simulator,name=iPhone 17' build`.
4. Tests: same command with `test`. Report the pass and fail counts.
5. Update `tasks/progress.md` (Current Phase, Active Story, Next Recommended Story, Blockers, Last Validation, Last Updated: today).
6. Commit: `chore(release): bump to 1.6.3 (42)`.

## Step 3: simulator QA

Run on iPhone SE (3rd gen) and iPhone 17, English and Hebrew, default and largest Dynamic Type. Take a screenshot of each check and save it under `docs/qa/releases/1.6.3/screenshots/`.

- Fresh install, guest: Home fits, both Home actions visible.
- Tab bar says Résumé and Tools (and the Hebrew labels).
- Guest opens the Design gallery, picks a layout, goes back Home. The first Optimize preselects that layout.
- Export with free downloads used up: the W2-A paywall copy shows. Continue stays disabled until an offer is chosen.
- iPhone SE paywall fits the screen.
- Count the expert tools on the Tools tab. App Store screenshot 5 says "Six expert tools". Report the real count.

Write `docs/qa/releases/1.6.3/qa-report.md` with a pass or fail row per check, and commit it.

GATE 2: ask me "Push release/1.6.3 and open a PR?" On yes, push and open a PR to main titled `Release Resumely 1.6.3 (42)`. The body lists what ships (the table in release-plan.md) and the QA results. Wait for CI. Report the result.

## Step 4: my phone checklist (founder step)

Tell me: "Run the 1.6.2 store-install checklist on your phone now: docs/qa/releases/1.6.2/store-install-checklist.md. Reply 'checklist passed' or paste what failed." Then wait. Do not continue until I say "checklist passed".

## Step 5: archive and upload

GATE 3: ask me "Archive 1.6.3 (42) and upload to App Store Connect?" On yes:

1. Key check (prints only the prefix): `grep -o -E "^SUPABASE_ANON_KEY *= *(eyJ|sb_publishable_)" Secrets.xcconfig`. It must show `sb_publishable_`. If it shows `eyJ` or nothing, STOP and tell me. Do not edit the file yourself.
2. Archive:
   `xcodebuild -project "ResumeBuilder IOS APP.xcodeproj" -scheme "ResumeBuilder IOS APP" -configuration Release -destination 'generic/platform=iOS' -archivePath build/Resumely-1.6.3-42.xcarchive -allowProvisioningUpdates archive`
3. Check the key inside the archive:
   `/usr/libexec/PlistBuddy -c "Print :SUPABASE_ANON_KEY" "build/Resumely-1.6.3-42.xcarchive/Products/Applications/ResumeBuilder IOS APP.app/Info.plist" | cut -c1-15` must print `sb_publishable_`. If not, STOP.
4. Check the version inside the archive: `CFBundleShortVersionString` is `1.6.3` and `CFBundleVersion` is `42`.
5. Upload: create `build/ExportOptions.plist` with `method` = `app-store-connect`, `destination` = `upload`, `signingStyle` = `automatic`. Then run
   `xcodebuild -exportArchive -archivePath build/Resumely-1.6.3-42.xcarchive -exportOptionsPlist build/ExportOptions.plist -exportPath build/export -allowProvisioningUpdates`.
   If signing or upload fails, stop and tell me to do it in Xcode Organizer (Distribute App > App Store Connect > Upload). Do not try other workarounds.
6. `build/` must stay out of git.

## Step 6: TestFlight check

When build 42 finishes processing, tell me to install it from TestFlight and do this on the phone:

- Fresh install, guest flow, Design gallery, sign in, optimize, export a PDF, sign out, sign in again, delete a test account.
- Then I check Supabase Logs Explorer (project brtdyamysfmctrhuankn, `edge_logs`): build 42 refresh returns `200`, and there are no 401 rows for build 42.

Wait for me to say "TestFlight passed".

## Step 7: App Store submission (the release)

Prepare, but do not submit:

- "What's New" text, English and Hebrew, at most 4 short lines each. Plain, specific, no hype. Cover: clearer Home and tabs (Résumé and Tools), browse designs before you optimize, clearer download offers, iPhone SE fixes.
- Screenshots: keep the current set unless I say otherwise. Remind me to look at the live set in App Store Connect first. If the live set says "ATS score" (the old v1 set), upload `dist/app-store-screenshots/app-store-v2/` with this version.
- The full submit checklist in App Store Connect: new version 1.6.3, attach build 42, paste What's New, export compliance answers same as 1.6.2, release option "Manually release after approval".

GATE 4: ask me "Submit 1.6.3 (42) for App Review?" I submit it myself in App Store Connect, or tell you to do it if you have a working App Store Connect tool. Do not submit without this yes.

## Step 8: close out

After submission:

1. Merge the release PR only after I say yes (GATE 5).
2. Update `tasks/progress.md` and `tasks/session-log.md`: 1.6.3 (42) submitted, date and time in Israel time.
3. Report: `git status --short --branch`, `git log --oneline @{u}..`, the PR link, the build number, and a "NOT done" list.
4. When Apple approves, tell me so I can press Release. After release, the next items are revoking the old Resumely JWT secret (needs my yes) and the W2-B work.
