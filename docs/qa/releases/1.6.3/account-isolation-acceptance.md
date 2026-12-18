# 1.6.3 (44) account isolation: iPhone acceptance test

Fix under test: PR #256. Device: iPhone 13 (the device that reproduced the bug on build 43). Time: about 20 minutes.

Build check (2026-12-06): App Store Connect shows 1.6.3 "Ready for Distribution" with build 44. The public App Store lists 1.6.3, released 2026-12-03 23:42 UTC. So the public build is the fixed build, and this test runs on the App Store install, which is what users have.

Out of scope: stored-file deletion (#255). Billing and purchases: do not buy anything.

## Setup

1. Delete Resumely from the phone, then install it from the App Store. In Settings > General > iPhone Storage > Resume AI, confirm version 1.6.3. Optional: on TestFlight, the build number shows as (44).
2. Create two disposable accounts with plus-addressed emails on your own inbox, for example `you+qa-a@...` and `you+qa-b@...`. Call them A and B.
3. Synthetic data only. Use two short fake résumés with no real personal details:
   - A: "Alex Alpha", job target "Lighthouse Keeper", company "Alpha Test Co".
   - B: "Blair Beta", job target "Glassblower", company "Beta Test Co".
   The job titles are the markers: if you ever see "Lighthouse" in B, or "Glassblower" in A, the test fails.

## Steps

| # | Do | Pass if |
|---|----|---------|
| 1 | Sign in as A. Upload A's résumé, tailor it for "Lighthouse Keeper at Alpha Test Co". | Optimization finishes with a score. |
| 2 | Open Me. Write down A's Latest Resume title and score, and the Applications list. | One Alpha application with its score. |
| 3 | Me > Sign Out. | Me shows no Alpha data. "Sign in to track applications." shows. |
| 4 | Sign in as B immediately, no relaunch. Open Me and Résumé. | No Alpha application, no Alpha Latest Resume, no Alpha score. Empty states only. **This is the step build 43 failed.** |
| 5 | As B, upload B's résumé and tailor for "Glassblower at Beta Test Co". Open Me. | Only the Beta application, Beta Latest Resume, Beta score. |
| 6 | Force-quit (swipe up from the app switcher). Relaunch. Open Me. | Still B, still only Beta data. **Build 43 kept the old score and Latest Resume here.** |
| 7 | Tap B's Latest Resume to open the preview. | Opens the Beta résumé. No error (build 43 gave an HTTP 400 here). |
| 8 | Sign out. Sign in as A. Open Me and Résumé. | Only Alpha data. No Glassblower anywhere. |
| 9 | Force-quit and relaunch as A. Open Me, then tap Latest Resume. | Still only Alpha data, and the preview opens. |
| 10 | Turn on Airplane Mode. Relaunch. Open Me. Turn Airplane Mode off, force-quit and relaunch again. | Offline: A's data or an empty state, never B's. Online: A's data only. |

## Record

For each step: pass or fail, plus a screenshot of Me for steps 4, 6, 8 and 9.

Any fail at step 4, 6 or 8 is a cross-account data leak in the live app. Stop and report it with the screenshot.

## Cleanup

Delete both test accounts from inside the app (Me tab, Delete Account) once the test passes. Note whether deletion worked, but file deletion details belong to #255, not to this test.
