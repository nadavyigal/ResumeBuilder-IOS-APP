## 2026-12-16: iPhone 13, Resumely 1.6.3 (44)

Used iPhone Mirroring with two test accounts. A showed 70%, an optimized résumé and no applications. Preview briefly showed “Preview unavailable” before loading automatically. The full résumé opened. No HTTP status was visible. Saving an application from Preview opened a blank sheet. After force-close and relaunch A still had no applications.

Sign-out cleared A's details. The founder signed in as B. Me showed no score, Latest Resume or applications. Saved Resumes was empty. Home, Résumé and Me showed no A data before or after force-close and relaunch. Signing B out returned to Guest.

Updated tasks/progress.md, tasks/todo.md and tasks/session-log.md. Leave application row isolation open until a populated list can be tested. No accounts deleted or app code changed.

## 2026-12-03: Resumely build 44 account isolation

Build 43 carried application rows and optimization metadata across sign-ins. The list cleared after a cold launch, but the 39% score and Latest Resume entry remained. The preview returned a server error. Build 43 passed PDF export, session refresh, and disposable-account deletion.

Build 44 binds the locally saved optimization to its owner and recovers legacy unowned IDs from history using a fresh authenticated request. The tab state is rebuilt when leaving a signed-in account. The Me tab reloads applications for the active account and drops late responses. Authenticated GETs bypass the shared HTTP cache.

## 2026-11-30 Resumely W2-D local implementation

Used the `ios-ux-wave2d` worktree for `claude/ux-wave2d`. Updated Home, the tab bar, the Résumé and Tools destinations, the Tools shortcut and rewrite copy, and the English/Hebrew string catalog. Updated the existing rewrite copy assertion and the task records. The branch was advanced to `fb83344` after #246 and #247 landed during the session.

The simulator build redirected API and authentication to loopback and disabled analytics. Verified the iPhone 17 Debug build and full suite, the iPhone SE file picker and sample flow in English and Hebrew, and the first viewport with all five tab labels at default and largest accessibility text size. The largest-text fix places file requirements after the two actions and retains those requirements in the upload accessibility label.

The Home copy and type-size follow-up removed the free-use promise in English and Hebrew. The standard heading is 20 points. The short-screen accessibility layout gives the fit explanation and both actions room to fit before the tab bar, with scaled type and no decorative badge.

Extended the first-screen accessibility layout to iPhone 17. Verified both Home actions and right-to-left order at the largest text size on both devices in English and Hebrew. The full iPhone 17 suite returned 758 passed, 11 skipped, and zero failures. W2-D is in draft PR #251. L4 and L5 remain founder-run checks. W2-C has a separate gate.

## 2026-11-10: GoTrue parsing and source reconciliation (#227)

After the separate #226 ordering fix passed its suite and was pushed, merged its source9d2fc2c locally into #227. Both sets of notes and main's #228 live-release record are retained, with row12 still marked unrun as specified. A merge-resolution script stopped early because a historical lesson contained a literal marker example; a subsequent shell commit retained three note conflicts. Caught before push, resolved all anchored conflict-marker lines and amended only that unpublished merge. Swift source merged without conflicts.

Exposed the existing pure GoTrue parser to tests without changing its baseline behavior; three modeled provider errors then failed. Replaced the homogeneous dictionary decoder with heterogeneous JSON plus nonempty string fallbacks. Five new tests cover numeric reauthentication, reset-email rate limiting, ordinary message keys, mixed/null/empty fields and malformed/non-JSON responses. Independent review approved; combined full-suite evidence and hosted review are recorded in the current precheck. No live password/reset operation, new UI copy, version bump, upload or release. Store-version check confirmed live1.6.0; all7 measurement-contract tests pass. Taste: useful readable errors; existing provider wording/voice; no added filler; scope limited to parsing and required source reconciliation. No new dependency or skill changes.

## 2026-11-30 Resumely W2-C local verification

Added the guest gallery and sample preview in `GuestDesignGallery.swift`. Wired the gallery and Home handoff in `DesignTabView.swift` and `MainTabViewV2.swift`. The Design view model resolves the selected slug against the authenticated catalog after the first optimization. Added English and Hebrew catalog entries and a regression in `LiveEndpointStabilizationTests.swift`.

The bundled layouts avoid the token requirement while guests browse. The Debug build and full iPhone 17 suite passed. The iPhone SE smoke used local test endpoints and verified the gallery, preview and Home handoff in both languages. Captures are in `~/ux-audit/resumely/wave2c-shots/`. W2-C is local for the separate push and draft PR gate.

## 2026-11-10: PR #227 suspended-refresh security repair

Executed the first task in the founder-approved progress plan. Used existing clean `claude/ios-password-reset` checkout at `/Users/nadavyigal/Developer/resumebuilder-worktrees/ios-password-reset`; fetched and matched remote head b9a4c43 before editing. Root cause: AppState installed a late refresh unconditionally, and AuthService persisted it before the caller could validate ownership. Explicit session assignments now invalidate a generation and cancel old work; validated credential rotation keeps that generation stable. Both refresh entry points share the guarded path, stale failures cannot sign out a replacement account, and old cleanup cannot clear the replacement refresh task.

Regression evidence: 11 tests / 14 failures on old production source; fixed targeted run 31/31 passes. Full suite 739 XCTest cases (11 skipped, no failures) plus 5 Swift Testing cases passes, including independent-review additions for persistence and old/new refresh coalescing. Final cleanup rebuild/full suite passed again with the same counts; git diff --check clean. Results: /tmp/resumely-session-final-20261110.xcresult. The independent reviewer made no production calls and reported no remaining findings. This task does not resolve the separate GoTrue parsing P2 or #226 credits finding and does not authorize merge, upload or release. No build/version changes.

## 2026-11-10: PR #226 credits-ordering follow-up

Created `/Users/nadavyigal/Developer/resumebuilder-worktrees/ios-credits-response-ordering`, branch `fix/credits-response-ordering`, from remote pricing head 06d367c. The original pricing checkout has an existing date-only progress edit and was left intact. Locally merged main 2b6367a; preserved #228's live1.6.0 record and all pricing submission history while resolving the progress-file conflict. No product PR was merged.

Baseline three reversed-response regressions produced four assertion failures. The repair invalidates older reads on each new read, unlock/purchase balance write (including nil balance), sign-out and session install. Targeted six ordering plus three existing export-usage tests pass. Independent read-only review approved the scoped fix and retained a separate successful-unlock/session-switch P2 for later repair. Payment QA row12 is corrected to unrun as specified; its fast-grant observation remains. Full results and push head are recorded in the PR precheck. No live billing, transaction, upload or submission action. Taste check: useful user state correction; existing UI/voice preserved; no product filler introduced; scope restricted to ordering/evidence repair. Retrospective: explicit held responses reproduced the bug; a nil-balance unlock must invalidate reads as well.

## 2026-10-31 — Track T1, iOS payment blockers

Fixed the three open #226 findings test-first and prepared the launch documents. Committed and pushed on the founder's yes (d1d0f98, c4c4b52). Files changed: `AppState.swift`, `StoreKitManager.swift`, `ExportPaywallSheet.swift`, `OptimizedResumeView.swift`, `ResumePreviewWebView.swift`, `project.pbxproj`, test files, `Resumely.storekit`, new `StoreKit Tests.xcscheme`, `StoreKitRequired.xctestplan`, `docs/qa/2026-10-31-*.md`, `audit/pricing-v2-t1/`.

Decisions: probe with a local-only product because real products now exist in App Store Connect; keep D1 although 38 of 39 real accounts hold 3; recommend reusing the 1.5.7 draft as 1.6.0.

**Next action:** PR pre-check on a yes, then the founder's StoreKit run on a real iPhone.

Taste check for the session-isolation repair: better for users, yes, sign-out stays effective; product voice, yes, no copy change; AI filler, none introduced in product; scope, yes, only refresh isolation and its required records/tests. Retrospective: suspended continuations exposed the race; independent review strengthened the coalescing test handshake. No skill changes or new dependencies needed.

Older entries: [tasks/archive/session-log-to-2026-10-29.md](archive/session-log-to-2026-10-29.md).
