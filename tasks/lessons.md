## 1.6.4 · StoreKit test isolation

**Rule:** Match the actor isolation of the app's offer helpers when adding XCTest cases to the separate test target.
**Why:** The app target defaults to MainActor. The new per-download tests called those helpers synchronously from a nonisolated test case. The app built while the test target failed to compile.

## 2026-12-30: Gate the upload, not only the screens that lead to it

**Category:** Privacy / iOS data.
**Rule:** When a person must confirm something before data may enter their account, check it in the function that uploads. Asking at sign-in alone leaves a new gap for every order of events. After a no, clear every copy on screen as well as the saved id. Save an answer and the thing it is about as one value.
**Why:** On PR #272 two review rounds each found another way around a question asked only at sign-in. One check in `ensureUploadedResumeForCurrentJob` closed them together.

## 2026-12-30: A system alert ignores the app's own Hebrew switch

`UIAlertController` aligns its text by the phone's language. With Hebrew chosen inside the
app on an English phone, the words were Hebrew but sat on the left, and
`traitOverrides.layoutDirection` on the window did not change it.
Rule: a prompt whose Hebrew matters is a SwiftUI view that gets `layoutDirection` and
`locale` from `LocalizationManager`, with a Hebrew screenshot taken on an English phone.

## 2026-12-03: Place new account behavior in the V2 feature tree

**Category:** iOS architecture.
**Rule:** When extending behavior that is still implemented under the legacy Features tree, move the affected implementation under Features/V2 as part of the change.
**Why:** Review caught new account-aware application loading in two legacy files. Moving both callers and their view model keeps the account feature together.

## 2026-12-03: Bind private iOS read and view caches to the account

**Category:** Auth / iOS data.
**Rule:** Give persisted résumé state an account owner, discard responses from superseded sessions, and bypass shared HTTP caching for authenticated reads.
**Why:** In build 43, a second sign-in showed the previous account's application rows, and the prior score and Latest Resume entry persisted across a cold launch.

## 2026-11-30: Measure both initial Home actions against the tab bar at AX5

**Category** SwiftUI accessibility.
**Rule** At the largest accessibility size on a short viewport, let file requirements follow the upload and sample actions while retaining that information in the upload button's spoken label.
**Why** The upload button fit, but the expanded file requirements pushed the sample action behind the tab bar on iPhone SE.

## 2026-11-30: Check copy assertions when applying a wording decision

**Category** Copy tests.
**Rule** Before the full suite, search tests for the old phrase and update any exact or fragment assertion that the approved wording changes.
**Why** The W2-D rewrite description passed the general claims checks but the first suite still required the old ATS-friendly fragment on that specific card.

## 2026-11-27: Wait for the screen to render before taking simulator evidence

**Category:** Simulator QA.
**Rule:** Wait for visible screen content after a cold launch and inspect each capture before using it as evidence.
**Why:** During W1 verification a fixed three-second wait captured the white launch screen on the iPhone 17. Retrying after the dark app content appeared produced the intended view.

## 2026-11-11: `git grep -E` has no `\b`; count uses with `-w` before deleting

The repo audit counted `Font.app*` uses with `git grep -nE '\.appBody\b'`, got zero, and deleted `AppTypography.swift`; the build then failed in three components. `git grep` ERE treats `\b` as a literal, so every count was zero. Use `git grep -w <name>` (or Python `re`) to prove a symbol is unused, and let the compiler confirm before committing.

## 2026-11-10: GoTrue errors are heterogeneous JSON

**Category:** Auth / API.
**Rule:** Decode error objects as heterogeneous dictionaries and select nonempty readable strings from msg/message/error_description/error. Numeric status codes, nulls and nested details must not cause the whole parse to fall back to raw JSON.
**Why:** The [String:String] decoder rejected modeled numeric-code reauthentication and reset-email rate-limit errors. Five new cases reproduce those failures, retain existing fallbacks and cover malformed/unsupported responses without a live auth call.

## 2026-11-10: Stop a merge workflow when its resolution script fails

**Category:** Git / tooling.
**Rule:** Run dependent merge-resolution and commit commands in separate checked steps, or fail the shell immediately on script errors. Check anchored conflict-marker lines rather than a substring that can also occur in a historical lesson.
**Why:** A resolution script stopped after encountering a literal conflict-marker example in lessons; the subsequent shell commit still ran, retaining markers in three notes. It was caught locally before push, resolved while preserving both sets of records, and the unpublished merge commit was amended. No published history was rewritten.

## 2026-11-10: Refresh ownership must be checked before persistence

**Category:** Auth / concurrency.
**Rule:** Treat every explicit sign-in/session installation as a new generation, even with identical credentials. Validate the captured generation and cancellation before synchronously persisting and installing refreshed credentials; legitimate token rotation stays within that generation. Old failures and cleanup must not affect a replacement generation.
**Why:** A cancelled request may still return. Checking only account IDs or cancelling a task did not stop a suspended refresh from restoring the signed-out session and retrying its password change. Guarding only AppState also left stale credentials in Keychain because AuthService persisted first. New regressions fail on the old source and pass after the repair.

## 2026-11-10: A fixed number of yields is not an async test handshake

**Category:** Tests.
**Rule:** Before releasing a held response, wait for an explicit caller-entry handshake on the same actor instead of assuming a fixed number of Task.yield calls proves the caller joined.
**Why:** Independent review caught a potential false failure in the new old-account/new-account coalescing regression: a late third caller could legitimately start after completion. The MainActor handshake proves it entered while the request is pending. Also wait for a simulator to be booted before using simctl spawn to reset its preferences; xcodebuild may shut it down after a run.

## 2026-11-10: Authoritative credits writes invalidate earlier reads

**Category:** Payments / concurrency.
**Rule:** Give every credits read a generation and reject superseded replies before applying both balance and subscription usage. Invalidate older reads synchronously when an unlock or verified purchase updates state, even with no returned balance; do not wait for its follow-up Task to begin.
**Why:** Two post-export reads completed backwards and the older balance/Pro count won. A read started before an unlock could also undo the unlock's new balance before the next read completed. Six stubbed-response regressions cover these boundaries without real purchases. Preserve physical-test limitations: a normal fast grant does not prove kill-before-grant recovery.

## 2026-11-05: Re-read the live deployment right before a redeploy

I read the live Vercel deployment id at 11:3x, then redeployed that id at 12:4x to pick up an env change. In between, web PR #207 merged and auto-deployed at 11:52. My redeploy rebuilt the older 09:39 source; it only failed at build, so production was not rolled back. The 11:52 auto-deploy had already picked up the env change.
**How to apply:** right before `vercel redeploy`, run `vercel inspect https://www.resumelybuilderai.com` again and compare its created time with the env change time. If the live deploy is newer than the env change, no redeploy is needed.

## 2026-11-05: Read the ledger before trusting a reported number

A phone report of "4 left" after an interrupted purchase was wrong: the app had been closed inside Apple's sheet, Apple dropped the purchase, and the server balance was 0. PostHog (`paywall_viewed`, then `app_launched`, no `purchase_started`) and the empty `/api/v1/iap/verify` log proved it in minutes.
**How to apply:** for any payment row, read `credit_transactions` for that user and the verify log before recording a pass or chasing a bug. Ask for a screenshot, not a typed number.

## 2026-10-30: State placed inside `#if DEBUG` passes every test and breaks Archive

S4 added three `@State` lines next to a DEBUG-only smoke flag, inside its `#if DEBUG`
block, while the buttons and sheets that use them are in normal code. Debug builds and
all 678 tests passed; a Release or Archive build would have failed with "cannot find in
scope". Found by the second-model review, not by tests. Rule: any change that touches a
`#if DEBUG` block gets a Release build before done:
`xcodebuild build -configuration Release -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO`.

## 2026-10-29: A Hebrew smoke harness run leaves the simulator in Hebrew for tests

`--smoke-paywall --smoke-he` calls `LocalizationManager.setLanguage(.hebrew)`, which is
saved in the app's defaults (`app_selected_language`). The next `xcodebuild test` on the
same simulator ran with Hebrew strings and 30 English-string tests failed. The code was
fine. Rule: after any `--smoke-he` screenshot, run
`xcrun simctl spawn <device> defaults delete Resumebuilder-IOS.ResumeBuilder-IOS-APP app_selected_language`
before running tests.

## 2026-10-22: Per-identity state must say what happens at each identity change

Two bugs in two days had one shape. #202: the upload cache had no identity, so a
signed-in user reused a guest's résumé id. #204: consent was keyed to the identity,
but a guest who agreed before the anonymous session existed was asked again once it
started. The app has three identities on one phone: `guest` (no session), the
anonymous Supabase user, and a real account. Rule: anything stored per identity
(cache, consent, baseline) names its rule for guest → anonymous (same person: carry),
anonymous → account with the same id (same person: keep), and any change to a
different account or a sign-out (different person: drop or ask), with a test for each.

## 2026-10-21: New release worktrees need their ignored local configuration

Before building a new iOS worktree, provision the gitignored `Secrets.xcconfig` from the existing verified local worktree without printing its contents or committing it. The 1.5.4 bump's first Release attempt stopped before compilation because the base configuration file was absent; no source change was needed.

## 2026-10-19: A full-screen cover drops the app's right-to-left direction

The Home check screen (`fullScreenCover`) showed Hebrew text in a left-to-right layout:
icons on the left, résumé on the left. The locale reached the cover, so the copy was
Hebrew, but `layoutDirection`, set once at the app root, did not. Build and all tests
passed; only the Hebrew screenshot showed it.
Rule: any `fullScreenCover` or `sheet` content sets
`.environment(\.layoutDirection, localization.layoutDirection)` itself (Profile already
does), and every new modal gets a Hebrew screenshot before done.

## 2026-10-16 — An opt-in API flag is only safe if every consumer of the response knows the new item

The web optimizer holds back job-post lines the résumé never says when the request
carries `confirmJobPhrases: true`, and returns them as review groups the user must
confirm. iOS applied every review group automatically (`applyAll`), so sending the
flag alone would have confirmed every held claim for the user, the exact thing the
flag exists to prevent. Rule: before opting into a response shape, list every place
that reads it (here: auto-apply, the legacy review screen's default selection, and
Resume Diagnosis's "applied" list) and make the new item opt-in at each one.
`ConfirmPhraseSelection` is the one rule for which group ids go to apply.

## 2026-10-16 — A client gate stricter than the server it feeds loses users

The Home job step required 100 pasted words and a link with http(s)://, copied from the web
public free check. The tailoring path it actually feeds (`upload-resume`) needs only
non-empty text. 4 of 5 people who picked a résumé stopped there (build 1.5.1 (29)).
Rule: a client-side minimum names the server route it mirrors, and differs per route when
the routes differ (`JobInputPolicy.Destination`: 50 words to tailor, 100 for the public check).

## 2026-10-16 — A Hebrew smoke run leaves the simulator in Hebrew, and 17 unit tests fail

`--smoke-he` calls `LocalizationManager.setLanguage(.hebrew)`, which persists
`app_selected_language` in the app's UserDefaults on that simulator. The unit tests run in the
same app host, so the next full run had 17 failures expecting English filenames and copy
("קורות חיים.pdf" instead of "Resume.pdf"). A rerun once the setting read "en" passed 437/437.
Rule: after a `--smoke-he` run, relaunch with English (or reset `app_selected_language`)
before running the suite, and read language-shaped failures as state first.

## 2026-10-12 — The backend's "unknown" defaults are strings, not nulls

When the web API cannot read a job's title or company it stores the literal strings
"Job Position" / "Company Name" (and the review flow falls back to "Position"). They
decode as ordinary non-nil values, so every `if let title = ...` header rendered them:
the optimized preview read `Company Name Job Position` (Maya capture, 2026-10-12).
Rule: label fields from the API go through `JobLabel.title` / `JobLabel.company` at
decode, so "unknown" is `nil` everywhere at once instead of being checked per view.
Fixing the web default (PR #168) does not fix rows that are already saved, so both sides
are needed. Each sentinel belongs to its own field: one shared set erased a company really
named "Position" (PR #188 review, 2026-10-16).

## 2026-09-09 — A localized String in a SwiftUI body freezes at the language it was built in

`NSLocalizedString` / `String(localized:)` resolve eagerly during body evaluation and
hand back a plain `String`. The runtime language override (`Bundle.setAppLanguage`)
mutates a global that SwiftUI cannot observe, so if the enclosing body is not
re-evaluated on a live HE/EN switch, the previous language's text stays on screen.
`Text("literal")` is a `LocalizedStringKey` and is resolved at render time against
`.environment(\.locale, …)`, which is why every neighbouring string switched correctly
and only the `NSLocalizedString` one leaked Hebrew into the English upload card.
Rule: user-facing copy in a view body is `LocalizedStringKey`, never a resolved `String`.
Corollary: `ViewThatFits` candidates are evaluated in the layout pass, so an
`@Observable` read that only happens inside one (here `languageSwitcher` reading
`localization.language`) does not register a body dependency.

## 2026-09-05 — Cohort age is not a conversion deadline

A mature D7 denominator also needs an upper conversion bound. Test generated query logic with late converters and current internal-person classification, not only SQL string fragments. Fail incomplete backend responses rather than treating them as empty cohorts.

**Date:** 2026-09-09
**Category:** UX
**Rule:** Changing a user-facing English string is a two-file change: `NSLocalizedString` keys ARE the lookup keys in `Resources/Localizable.xcstrings`, so editing the English text orphans its Hebrew translation and leaves the old claim live for HE users. Grep the catalog for the old string before editing, and update key + `he` value together. Verify by grepping the built `.app/he.lproj/Localizable.strings`, not just the source.
**Why:** WP-75 S4 removed a false "export unlimited PDFs" claim from the Me tab. Both affected strings had `state: translated` Hebrew values that asserted the same thing (`ולייצא PDF בלי הגבלה`). Fixing only the Swift would have shipped the corrected claim in English and the uncorrected claim in Hebrew, while also silently dropping both translations to the English fallback. The catalog has 948 keys and two languages, so nothing about this fails loudly.

**Date:** 2026-09-09
**Category:** UX
**Rule:** Before "fixing" reported guest-gating copy, check which flag the surface actually reads. `AppState.isAuthenticated` means *real account* (`session?.isAccountSession == true`); `hasSession`/`canOptimize` include anonymous sessions. A surface gated on `canOptimize` is already correct for guests and needs no change.
**Why:** Growth's WP-75 first-run review reported the sign-in-to-export implication on the "Me and free-check" copy. The free-check surface was already correct: `HomeTabView` gates its wall on `canOptimize` and `HomeActivationState.atsComplete` was already scoped by comment to users with no session at all. Only the Me tab's `signInValueCard` was actually false. Editing the free-check copy on the strength of the report would have been a regression against a deliberate earlier fix.

---

# Lessons — ResumeBuilder iOS

> Self-learning memory. Read at the start of every task.
> Add a lesson immediately after any: mistake, user correction, failed build, bad pattern,
> broken test, poor AI output, broken PDF, bad template render, repeated mistake.

## Lesson Format

**Date:** YYYY-MM-DD
**Category:** Build | SwiftUI | API | Resume Output | PDF | Template | UX | Auth | TestFlight | General
**Rule:** _One sentence rule to follow in future tasks._
**Why:** _What went wrong or what the user corrected._

---

**Date:** 2026-09-02
**Category:** Build
**Rule:** If Git reports truncated packfiles or an invalid base-tree object, stop committing in that object database and recover through a fresh clone; do not delete or rewrite shared packs while other worktrees and the founder's dirty checkout depend on them.
**Why:** The 1.5.0 release commit failed at tree construction because two shared packfiles were "far too short" and a tracked workspace object was unreadable. The validated source and archive remained intact, so a clean clone was safer than an in-place destructive repair.

**Date:** 2026-09-02
**Category:** TestFlight
**Rule:** Audit the root of every signed archive for unintended source-adjacent resources; file-system-synchronized Xcode groups automatically copy non-source files unless each internal document is a target membership exception.
**Why:** The first 1.5.0 archive succeeded but bundled 11 internal Markdown troubleshooting and agent-prompt files. They contained no detected credential assignment, but they are not runtime assets and must not ship.

**Date:** 2026-09-02
**Category:** Build
**Rule:** When replaying an old feature branch after a safety parameter was added to a service call, resolve every call site explicitly to the current safe default and let a fresh build enumerate any stale signatures.
**Why:** PR #147 predated `acceptScoreDecrease`; its production call and two protocol test doubles no longer compiled, and the nonisolated spies also could not decode the now-main-actor apply DTO. The production call keeps `false`; the spies match the full signature and run on `@MainActor` like the existing suite's expert spies.

**Date:** 2026-09-02
**Category:** Build
**Rule:** When a `nonisolated` wire DTO constructs a model that inherits the app target's default `MainActor` isolation, mark only the construction method `@MainActor`; do not broaden the DTO or the model's isolation to silence the compiler.
**Why:** Replaying PR #142 on current main failed because `GoTrueResponse.makeSession()` was nonisolated while `AuthSession.init` is main-actor isolated.

**Date:** 2026-09-02
**Category:** Testing
**Rule:** A test that reaches authentication network code must prove its behavior with an injected client; never let a live backend failure accidentally satisfy the assertion.
**Why:** PR #142's refresh-coalescing test passed only because Supabase rejected a bogus token and cleared the session; offline it did not test coalescing and failed for an unrelated transport reason.

**Date:** 2026-09-02
**Category:** Testing
**Rule:** To prove concurrent callers coalesce, hold the first stubbed request open until the second caller has reached the shared in-flight task, then assert one underlying call and both results.
**Why:** An immediate stub result can finish and clear `refreshTask` before the second task arrives, making the test scheduler-dependent.

---

**Date:** 2026-08-31
**Category:** API
**Rule:** Never decode a server-side *score gain* or other computed metric into a non-optional-typed `Int`; use the lenient Int-or-Double shape `ATSSuggestion` already uses. A fractional number does not degrade one field, it throws `dataCorrupted` ("Number 2.5 is not representable in Swift") and fails the **entire** response decode.
**Why:** Every optimization on production failed with "We couldn't parse the optimization response" from 2026-08-28. `/api/optimize` returns `fit.topGaps[].estimatedGain`, and web WP-59 S1 (#147) changed `estimateImpact` to return `Math.round(value * 10) / 10` (every real value between 0.36 and 3.75). Before WP-59 every gain was clamped to a flat integer 15, which is the only reason `OptimizeFitGap.estimatedGain: Int?` ever worked. `OptimizeFitResponseTests` stayed green throughout because its fixture hardcoded `"estimatedGain": 6` and `4`. **A fixture that predates a backend change is not a contract test.** Two structs away, `ATSSuggestion` already had the lenient Int-or-Double decoder for the same `estimated_gain` field, so the pattern existed and this struct was simply never given it. Also note the blast radius: a client-side decode fix cannot reach installed users until a new App Store build ships, so the same class of break is better mitigated by rounding on the server first.

---

**Date:** 2026-08-13
**Category:** TestFlight
**Rule:** Never infer the App Store Connect review build from the repository's current version metadata; cite the exact ASC candidate when verified, otherwise state that the build is unconfirmed and label telemetry-based clues as inference.
**Why:** The activation follow-up initially paired the founder's confirmed 1.4.9 review status with build 26 from `main`, while live external-looking build-27 telemetry showed ASC may already be ahead. The version claim was valid; the build claim was not verified.

---

**Date:** 2026-08-13
**Category:** Build
**Rule:** In zsh build wrappers, store an exit code in a task-specific variable rather than the read-only special parameter `status`.
**Why:** The first filtered regression wrapper reached the build result but failed before reporting it because `status` is read-only in zsh; rerunning with `task_status` produced the intended evidence.

---

**Date:** 2026-07-19
**Category:** Auth
**Rule:** Any user-initiated action that needs `session.accessToken` must go through `AppState.callWithFreshToken`, not a direct `session?.accessToken` grab — and any `catch` block that sets an error `@State` must have that state actually rendered somewhere in the view.
**Why:** Found live during the Story 13 physical QA gate: `SavedResumePickerSheet`'s row tap grabbed `appState.session?.accessToken` directly (silent no-op if nil) and caught download failures into a `downloadError` `@State` that was never bound to any view — so an expired access token ~2 hours into the QA session made every row tap look like it did nothing, no error, no feedback. The correct pattern already existed one call site away (`HomeTabView.prepareForSecondJob` uses `callWithFreshToken`); the picker just didn't follow it. Fixed in `SavedResumePickerSheet.swift`. Same `session?.accessToken else { return }` shape also existed in `ResumePreviewWebView.swift:229` (`downloadAndShare`) — fixed 2026-07-19 the same way: dropped the top-level guard (the local styled-HTML export path needs no token at all), wrapped the backend fallback download in `callWithFreshToken`, and added a `downloadError` `@State` rendered via a top overlay banner (matching `HomeTabView.errorBanner`), since the existing `errorMessage` state is only visible when `html == nil` and would stay invisible during a download failure on an already-rendered preview. `CreditsView.swift:35` has the identical shape but stays unfixed — it is currently inert (`BackendConfig.isMonetizationEnabled` is off) so not worth the scope.

---

## Lessons

**Date:** 2026-07-23
**Category:** Build
**Rule:** Treat an XcodeBuildMCP response timeout as an unknown build state; inspect the original `xcodebuild` process and log before retrying or stopping it.
**Why:** The 1.4.6 Release simulator build exceeded the tool's five-minute response window but continued normally and ended with explicit `BUILD SUCCEEDED` evidence.

**Date:** 2026-07-23
**Category:** Build
**Rule:** Before the first Xcode build in an isolated worktree, create its gitignored `Secrets.xcconfig` from `Secrets.xcconfig.template`; worktrees do not inherit the main checkout's local configuration.
**Why:** The review-prompt story's first red-test attempt stopped before compilation because the clean worktree had no `Secrets.xcconfig`, so it could not prove the intended missing-contract failure until the placeholder config was restored.

**Date:** 2026-07-23
**Category:** Build
**Rule:** Pass `-testLanguage` and `-testRegion` only to test actions; use simulator launch arguments or environment for locale-specific build-and-run smoke tests.
**Why:** WP-53's first `build_run_sim` attempt passed XCTest-only flags to a normal build, and xcodebuild correctly stopped with “The flag -testLanguage is only supported when testing.”

**Date:** 2026-07-23
**Category:** General
**Rule:** Never clear a persisted identifier before the network request that validates it; preserve the last known value on thrown requests and mutate only after an authoritative response.
**Why:** `reconcileLatestOptimization()` cleared `latestOptimizationId` before fetching history, and its setter immediately removed the UserDefaults key. A transient `NSURLErrorCannotConnectToHost` therefore permanently orphaned a completed optimization and locked the user out of preview/export on the next cold launch.

**Date:** 2026-07-23
**Category:** Test
**Rule:** Do not use a long `settled` UI predicate as the only smoke gate for continuously animated screens; verify a stable expected element plus a screenshot.
**Why:** WP-53's Home smoke rendered a complete interactive screen, but the 10-second settled predicate timed out because ambient UI animation kept changing the screen hash.

**Date:** 2026-07-23
**Category:** SwiftUI
**Rule:** Any `@MainActor` recovery method that awaits network state must invalidate or discard late results when the session or protected identifier changes while suspended.
**Why:** CodeRabbit review of WP-53 found that a late history success or failure could restore a signed-out user's optimization or overwrite a newer completion even after the destructive pre-request clear was removed.

**Date:** 2026-07-23
**Category:** Test
**Rule:** Bound async test polling with a deadline and fail explicitly; an unbounded `Task.yield()` loop turns a missing callback or continuation into a hung suite.
**Why:** CodeRabbit's PR #120 re-review found the suspended-history race tests would poll forever if recovery exited before registering the test continuation.

**Date:** 2026-07-21
**Category:** Analytics / measurement contracts
**Rule:** Gate a "user saw X" milestone on the thing the user actually saw, never on a sibling data fetch that merely usually accompanies it. When a screen has two independent paths to the same visible result, the milestone must be satisfiable by both. Sanity-check any new funnel event against a downstream event that depends on the same surface — if the downstream event can outrun it, the gate is wrong.
**Why:** `optimized_preview_rendered` was gated on `hasVisibleAppliedChanges`, i.e. the separately fetched `sections` array. But the preview's primary path renders from the backend using `optimization_id` alone (`resumeData: nil`), so a real résumé was on screen with `sections` empty whenever the detail fetch was slow, empty, or failing — a condition this codebase already had two lessons about (2026-05-26, 2026-05-24). The milestone was suppressed while `export_success`, which runs off the same rendered HTML, still fired: 1 preview vs 3 exports over 60 days, an impossible funnel. The gate shipped in the event's original 1.4.1 form and survived a Story 10 rewrite, so the event never worked and every activation figure derived from it was invalid. Fixed in WP-51 by judging visibility from the displayed markup (`PreviewActivationPolicy.hasVisibleRenderedContent`), stripping `<style>`/`<script>`/`<head>` so a chrome-only render still does not count. **Non-monotonicity in a funnel is a measurement bug until proven otherwise — an event that a later step outruns cannot be correct.**

---

**Date:** 2026-07-21
**Category:** General
**Rule:** Before working in a path advertised as a git worktree, confirm it with `git worktree list`. A directory under `.claude/worktrees/` may be a stale, gitignored partial copy rather than a registered worktree.
**Why:** WP-51 opened in `.claude/worktrees/reverent-buck-a366b2`, which looked like a worktree and contained 133 Swift files, but `git worktree list` did not include it and its copy predated the fix target by a month — `grep` for the emission site returned nothing there while the real repo had it. The real checkout was already on the task branch. Grepping a stale copy silently produces "the code doesn't exist" conclusions.

---

**Date:** 2026-07-21
**Category:** Test
**Rule:** Before blaming your diff for a blank/partial simulator screenshot, re-capture the same binary on a second simulator. The iPhone 17 sim returned black, then Home-with-invisible-hero, then fully-white frames for a build that rendered correctly on the SE, with the app process alive and no crash report.
**Why:** The invisible-hero frame mimics a real bug exactly — Home's `pageHeader`/`progressPath` are `.opacity(appeared ? 1 : 0)`, so a genuine failure to set `appeared` looks identical. Waiting longer made it worse, not better, so the existing 10-second-wait lesson is necessary but not sufficient. A second device is the cheap control.

---

**Date:** 2026-07-16
**Category:** Build
**Rule:** Do not infer that a long `xcodebuild` has finished from a transient process-list gap; wait for the original terminal session to return an explicit build result, because Xcode can move between child processes while post-compile work is still active.
**Why:** During Story 9 Release validation, a quiet whole-module build briefly showed no matching compiler process and was mistakenly interrupted while Xcode was still linking assets and finalizing the app, producing `BUILD INTERRUPTED` instead of valid pass/fail evidence.

**Date:** 2026-07-16
**Category:** Test
**Rule:** Run the test suite on the **iOS 26.5** simulator runtime, not 26.3.1. On 26.3.1 the XCTest host crashes with `malloc: pointer being freed was not allocated` (SIGABRT) in `ResumeDiagnosisViewModelTests.testViewModelStartsEmptyWithoutOptimizationId` and `OptimizedResumeViewModelTests.testATSInsightsExplainLowScoreAndExposeActions` — reproduced identically on clean `main`, so it is a runtime defect, not a code regression. Before blaming your diff for a signal-crash test failure, rerun the same tests on a clean `main` worktree as a control.
**Why:** The 2026-07-16 Story 9 session picked the *booted* iPhone 17 (iOS 26.3.1) by default, got 3 crash failures unrelated to the diff, and nearly misattributed them. Same classes passed 35/35 and the full suite 188/1/0 on the iOS 26.5 iPhone 17.

**Date:** 2026-07-16
**Category:** Test
**Rule:** Only the **app** target uses a `PBXFileSystemSynchronizedRootGroup`; the test target has an explicit file list. A new test file needs 4 `project.pbxproj` entries (PBXBuildFile, PBXFileReference, PBXGroup child, Sources build phase) or it is silently never compiled — and the build still reports **success**. Never accept a green build as proof a new test ran; confirm the red state first, or grep the build log for the test file name.
**Why:** A new `GuestDiagnosisContinuityTests.swift` referencing a type that did not exist yet still produced `** TEST BUILD SUCCEEDED **`. `grep -c PBXFileSystemSynchronizedRootGroup` returned 3 and was misread as "3 sync groups"; it was counting the section begin/end markers plus one `isa` line for the single app-target group. App sources (e.g. `JobInputPolicy.swift`) are genuinely auto-discovered and appear nowhere in the pbxproj, which makes the test-target exception easy to miss.

**Date:** 2026-07-16
**Category:** Test
**Rule:** Wait ~10 seconds before trusting a simulator screenshot of this app, and never call a partial-looking Home a regression without a re-shot.
**Why:** Two SE screenshots showed a blank or header-less Home and looked like a rendering regression. Both were captured mid-launch before Home's `withAnimation(.easeOut(duration: 0.55)) { appeared = true }` fade-in ran — `pageHeader` and `progressPath` are `.opacity(appeared ? 1 : 0)`, so they are genuinely invisible until it fires. A 10-second wait rendered Home correctly; there was no defect.

**Date:** 2026-07-16
**Category:** General
**Rule:** Compare branches with a two-dot tree diff (`git diff A B`) before believing a branch still has work to land. Three-dot (`git diff A...B`) shows what B changed since the merge base, which says nothing about whether A already contains that content.
**Why:** `git diff origin/main...codex/first-time-journey-release-a` showed 43 files and ~2958 insertions, implying Release A was unlanded. The two-dot diff showed **zero Swift differences** — PR #97 had already landed every line, and the branch was actually *behind* main (1.4.1/11 vs the submitted 1.4.2/12). Merging it as instructed would have regressed the version and re-added the removed `UIDeviceFamily` key.

**Date:** 2026-07-15
**Category:** General
**Rule:** Never pass Markdown containing backticks to a shell command through interpolated double-quoted arguments; write the body with `apply_patch` and pass it through a `--body-file` option.
**Why:** An inline `gh pr create --body` command allowed zsh to execute Markdown code spans, creating PR #97 with damaged prose even though the repository and release artifacts were unaffected.

**Date:** 2026-07-15
**Category:** General
**Rule:** In zsh inventory loops, never use `path` as a local variable because it is tied to `PATH`; use a neutral name such as `file_path`, and use plain `git apply` when an exact-base bulk patch does not need three-way fallback.
**Why:** A read-only dirty-file fingerprint command temporarily hid shell commands inside its process, and an unnecessary three-way patch attempt rejected an otherwise exact Release A source delta before the plain application succeeded.

**Date:** 2026-07-14
**Category:** Test
**Rule:** XcodeBuildMCP simulator gesture presets accept a maximum `delta` of 200 pixels; use repeated 200-pixel gestures for longer scrolls.
**Why:** The first optimized-preview diagnostic gesture requested 500 pixels and was rejected by tool validation before interacting with the app.

**Date:** 2026-07-14
**Category:** Test
**Rule:** `devicectl device process terminate` accepts `--pid`, not a bundle identifier; resolve the app PID from `device info processes` before requesting a physical-device relaunch.
**Why:** Story 6's first relaunch command passed the bundle identifier to an unsupported `--process` option, so termination did not occur even though the following launch request succeeded.

**Date:** 2026-07-14
**Category:** Test
**Rule:** Before physical-device automation, verify the connected iPhone is unlocked; signed build and installation can succeed while CoreDevice still denies launch with a locked-device error.
**Why:** Story 6 installed successfully on the connected iPhone 13, but the launch request was rejected by SpringBoard because the phone was locked.

**Date:** 2026-07-14
**Category:** Build
**Rule:** When a `let` result is assigned inside `do/catch`, complete every throwing validation before the assignment so the catch fallback is not treated as a possible second initialization.
**Why:** Story 6's first green build assigned the styled PDF URL and then ran a throwing text-layer check, so Swift correctly rejected assigning the fallback URL from the catch path.

**Date:** 2026-07-14
**Category:** General
**Rule:** If `gh pr edit` fails while querying deprecated Projects Classic cards, update the pull request title/body with the REST `repos/{owner}/{repo}/pulls/{number}` endpoint instead.
**Why:** Story 2 was pushed successfully, but `gh pr edit 94` aborted on the Projects Classic GraphQL deprecation before changing the PR metadata.

**Date:** 2026-07-14
**Category:** Test
**Rule:** Capture simulator screenshots with `xcrun simctl io <device> screenshot <path>`; `simctl screenshot` is not a valid top-level command.
**Why:** Story 2's first smoke evidence command used the obsolete command shape, so no screenshot was produced until the operation was routed through `simctl io`.

**Date:** 2026-07-14
**Category:** Test
**Rule:** When a Swift test harness has private stored state but tests need to construct it, provide an explicit initializer for the fixture inputs instead of relying on the synthesized memberwise initializer.
**Why:** Story 1's first green attempt failed to compile because private navigation flags made `FirstSessionJourneyHarness`'s synthesized initializer inaccessible, which also erased contextual typing in the stage assertion.

**Date:** 2026-07-14
**Category:** Build
**Rule:** If a focused build stalls at `ValidateCAS` while another repository owns a long-running `xcodebuild -list`, stop only the current build and retry after Xcode project coordination clears; do not terminate unrelated workspace processes.
**Why:** Story 1's first red test run reached `ValidateCAS` but never compiled while a separate RunSmart worktree held an `xcodebuild -list` process, so it could not provide valid red-state evidence.

**Date:** 2026-07-13
**Category:** General
**Rule:** On Figma's free FigJam plan, keep audit evidence and the roadmap on one page, use a single labeled contact sheet for large screenshot sets, and verify creation through the file URL/selection state when canvas capture times out.
**Why:** The direct new-board navigation completed despite a navigation timeout, canvas screenshots repeatedly timed out, and attempting a second page triggered the plan-upgrade gate; a one-page roadmap plus a 20-screen contact sheet remained reliable.

**Date:** 2026-07-11
**Category:** General
**Rule:** When the connected PostHog plugin advertises `read-data-warehouse-schema` but returns `Tool read-data-warehouse-schema not found`, use verified narrow `events`/`system.*` HogQL probes and `read-data-schema` rather than guessing columns.
**Why:** WP-41's required warehouse-schema discovery call was unavailable at runtime even though the tool appeared in the connected capability list.

**Date:** 2026-07-08
**Category:** Test
**Rule:** When verifying `.fileImporter`, pair runtime accessibility snapshots with a simulator screenshot because the system Files picker may be presented outside the app-scoped snapshot tree.
**Why:** Story 3's XcodeBuildMCP tap fired `resume_upload_cta_tapped` and `resume_file_picker_opened`, but `snapshot_ui` still showed Home; the simulator screenshot confirmed the iOS Files picker was actually open.

**Date:** 2026-07-08
**Category:** General
**Rule:** When updating PostHog `DataVisualizationNode` table insights through MCP, keep `tableSettings` to accepted keys like `columns`; `showTotalRow` is rejected.
**Why:** The first Story 2 insight update failed with a PostHog schema error because the payload included `tableSettings.showTotalRow`.

**Date:** 2026-07-06
**Category:** Test
**Rule:** Use the Xcode test target's displayed name in `-only-testing` selectors, including spaces, such as `ResumeBuilder IOS APPTests/...`.
**Why:** A focused MCP test run failed before compiling when invoked with the Swift module-style target name `ResumeBuilder_IOS_APPTests/...`; rerunning with `ResumeBuilder IOS APPTests/...` executed the intended analytics tests.

**Date:** 2026-07-05
**Category:** UX
**Rule:** When instrumenting "viewed" events on a tab kept alive but hidden via `opacity: 0`, fire on `isActive` (or tab selection), not `onAppear` alone — hidden tabs may never appear.
**Why:** WP-36 `optimized_viewed` / `export_cta_seen` did not fire in simulator smoke until the Optimized tab was actually selected; `MainTabViewV2` keeps all tabs mounted but only the active tab is visible.

**Date:** 2026-06-28
**Category:** Build
**Rule:** When broadening a response envelope for decode-only API use, make the envelope `Decodable` unless the app actually encodes it.
**Why:** Submit Package expert-report loading needed to decode `reports`, `expert_reports`, `data`, or a bare array. Leaving the envelope as `Codable` forced Swift to synthesize an encoder for alias-only keys and broke the build.

**Date:** 2026-06-25
**Category:** Build
**Rule:** The full test suite intermittently crashes the test host with `malloc: *** error for object 0x7ffd41cb7680: pointer being freed was not allocated`, always at the SAME memory address but in a DIFFERENT test each run (seen in `ResumeDiagnosisViewModelTests.testViewModelStartsEmptyWithoutOptimizationId` and separately in `OptimizedResumeViewModelTests.testATSInsightsExplainLowScoreAndExposeActions`) — this is a host-process-level instability, not a bug in any specific test or the app code under test. `xcodebuild -only-testing`/`-skip-testing` doesn't avoid it since it isn't tied to one test. The Debug build itself always succeeds clean, and every test that completes always passes. Don't chase this as a code bug; if it blocks a full-suite run, fall back to confirming the build is green plus spot-checking the relevant suites individually.
**Why:** Found while QA'ing PR #83's CodeRabbit fixes, after an unusually heavy run of back-to-back `xcodebuild` test invocations in one session (multiple full builds + test runs in under an hour). Verified pre-existing and non-deterministic by reproducing identically with the session's changes stashed out (against the already-committed PR #83 state) and by watching it hit a different, unrelated test on a later run.

**Date:** 2026-06-25
**Category:** SwiftUI
**Rule:** Before wiring new UI into an existing screen, `grep -rn "StructName("` across the whole app to confirm it's actually instantiated somewhere live — don't assume a file under `Features/V2/` is the live screen just because its name matches the tab.
**Why:** The redesign's target-reached/save-account celebration was wired into `ImproveView.swift`, which is never instantiated anywhere in the app (confirmed via repo-wide grep) — the live Optimized tab renders `OptimizedResumeView.swift` instead. The feature built correctly, compiled, and passed review of the diff, but no user would ever see it. Caught only by checking call sites, not by reading the diff.

**Date:** 2026-06-25
**Category:** UX
**Rule:** When implementing redesign screens that reference future backend/state capabilities, keep the UI honest by disabling or simplifying those affordances and recording the flag instead of presenting fake progress, fake point deltas, resumable jobs, paste-text diagnosis, or demo diagnoses as real.
**Why:** The Resumely activation redesign includes paste-resume, sample diagnosis, parser-stage progress, precise locked-tab hasResume/hasJob state, point-delta fixes, resumable offline analysis, and guest persistence claims that are not fully backed by current iOS/backend contracts.

**Date:** 2026-06-25
**Category:** Build
**Rule:** When the file picker and `UploadFilePreflight.mimeType(for:)` disagree on a type, widen preflight to match the picker's WP-18 intent — do not narrow the picker to match preflight. Check which direction actually serves the activation goal before "fixing" a mismatch.
**Why:** The redesign pass found this exact mismatch (picker allowed `.doc`, preflight rejected it) and "fixed" it by removing `.doc` from the picker — silently re-blocking Word `.doc` users, the precise WP-18 regression it was trying to prevent for `.docx`. The correct fix (applied in the 2026-06-25 QA pass) was to add `application/msword` recognition to `mimeType(for:)` so `.doc` actually works end-to-end, completing WP-18's intent instead of reverting it.

**Date:** 2026-06-24
**Category:** UX
**Rule:** Instrument the whole journey, not just the success terminal — a funnel that only fires the terminal event (e.g. `resume_uploaded`) makes every upstream drop-off unattributable.
**Why:** WP-16 showed an 81% guest→`resume_uploaded` drop with zero events in between, so the cause (never-tapped vs cancelled vs preflight-rejected vs upload-failed) was unknowable until WP-18 added the granular pick/upload events.

**Date:** 2026-06-24
**Category:** UX
**Rule:** Keep `.fileImporter allowedContentTypes` in sync with what preflight/backend actually accept — a picker narrower than the parser silently blocks valid users with no analytics signal.
**Why:** The picker was `[.pdf]` while `UploadFilePreflight` already accepted `.docx` (proven by `ScanViewModelTests.testDocxMimeTypeRecognizedByPreflight`), so Word-resume users couldn't even select their file and dropped invisibly.

### 2026-12-21 Save Application

**Date:** 2026-12-21
**Category:** SwiftUI
**Rule:** Use an item-driven sheet when the sheet requires a model created on tap.
**Why:** A separate presentation flag can open a sheet whose content still sees a nil model.

### 2026-06-23 (WP-12 Stories 2-4)
**Category:** Build
**Rule:** `try? decodeIfPresent(T.self, forKey:)` returns `Optional<Optional<T>>`; flatten with `(try? ...) ?? nil` before `if let`, not the double-binding pattern `if let x = ..., let x`.
**Why:** Using the pattern `if let x = try? decodeIfPresent(...), let x` caused the compiler error "initializer for conditional binding must have Optional type" because the inner unwrap target was already non-Optional. The correct pattern is `if let x = (try? decodeIfPresent(...)) ?? nil`.

**Category:** Build
**Rule:** Before adding a private `FlowLayout` (or any Layout type) to a new view, search the project for existing definitions — duplicating a non-private `struct FlowLayout` causes a redeclaration error.
**Why:** `FlowLayout` was already defined (non-private) in `RecruiterEyeViewCard.swift`. Adding `private struct FlowLayout` in `FitVerdictView.swift` caused a "invalid redeclaration" compile error.

**Category:** SwiftUI
**Rule:** `GradientButton(title:)` takes `LocalizedStringKey`, not `String`. Pass a string literal directly, not `NSLocalizedString(...)`.
**Why:** Passing `NSLocalizedString("Check Fit", comment: "")` (which returns `String`) to `GradientButton(title:)` caused "cannot convert value of type 'String' to expected argument type 'LocalizedStringKey'".

### 2026-06-23
**Category:** Build
**Rule:** When adding a new fallback key to an existing Codable decoder, decode the primary and alias values into local optionals before nil-coalescing.
**Why:** While adding `ResumeGap.detail` as an alias for the Fit payload, the first patch repeated the throwing-decode-inside-`??` pattern that has broken Swift builds before.

### 2026-06-23
**Category:** Build
**Rule:** If XcodeBuildMCP times out during scheme listing, check for and stop the leftover `xcodebuild -list` process before running manual `xcodebuild`.
**Why:** A timed-out scheme lookup left a stale Xcode project reader running, and subsequent manual builds hung before Swift compilation while coordinating project reads.

### 2026-06-23
**Category:** Test
**Rule:** In flexible decoders that probe a key as both scalar and nested object, wrap the nested-object probe in `try?` after scalar probes so a type mismatch does not abort the whole decode.
**Why:** `FitVerdict` decoded numeric `score` first, but the follow-up nested `score.overall` probe still threw a type mismatch and failed the snake-case payload test.

### 2026-06-19
**Category:** PDF
**Rule:** Any `WKWebView` used for resume preview or PDF export must have a `WKNavigationDelegate` and OSLog/analytics coverage for timeout, provisional, navigation, and PDF creation failures.
**Why:** The PostHog/error sweep found preview HTML could fail after `html` state was set, leaving a blank WebKit surface and no failure signal on the styled PDF export path.

### 2026-06-17
**Category:** General
**Rule:** To verify localization coverage authoritatively, run `xcodebuild -exportLocalizations -project X -localizationPath /tmp/loc -exportLanguage he`, then parse `/tmp/loc/he.xcloc/Localized Contents/he.xliff`: every `trans-unit` is a localizable string the build extracts (Text literals, LocalizedStringKey, String(localized:), NSLocalizedString). Units with an empty `<target>` are untranslated. This is the ground truth — far more reliable than grepping. Note: multi-argument format keys appear in the xliff `<source>` in POSITIONAL form (`%1$lld…%2$@`) but the catalog KEY is the literal as written in code (`%lld…%@`); translate under the literal key, give the value positional specifiers.
**Why:** During the 100% Hebrew sweep, grep kept missing strings; exportLocalizations gave the exact 190-string gap list and a 688/688 final coverage number.

### 2026-06-17
**Category:** SwiftUI
**Rule:** For UI strings produced in model/view-model/enum code that are consumed in MULTIPLE contexts (SwiftUI Text AND HTML/PDF/analytics/string-interpolation), localize at the String level with `NSLocalizedString(key, comment: "")` rather than `LocalizedStringKey`. NSLocalizedString routes through `Bundle.main.localizedString(forKey:)`, which the runtime language-override swizzle intercepts, so it returns the selected language everywhere. Use `LocalizedStringKey` only for params/returns consumed solely by `Text`/`Button`/`navigationTitle` (SwiftUI environment-driven). Keep dynamic/server data as plain String.
**Why:** `ResumeSectionType.displayName` is used in both `Text(...)` and the resume HTML builder (`.uppercased()` interpolation); LocalizedStringKey would break the HTML path, so NSLocalizedString is the correct uniform fix.

### 2026-06-16
**Category:** Test
**Rule:** `xcodebuild test` ending in `** TEST FAILED **` with an empty "Failing tests:" list and `malloc: *** error for object 0x...: pointer being freed was not allocated` plus "Restarting after unexpected exit" can be the pre-existing test-host teardown crash; confirm every suite reports 0 failures and the total test count matches baseline before treating it as a regression.
**Why:** During Hebrew localization work, the full suite reported all 88 tests passing with 0 failures yet still ended in the known teardown crash, and the unmodified base commit crashed identically.

### 2026-06-16
**Category:** SwiftUI
**Rule:** To localize UI text that reaches `Text` through a reusable component parameter or enum/view-model computed property, use `LocalizedStringKey` for static UI labels and keep dynamic/server data as `String`.
**Why:** Translating `Localizable.xcstrings` alone left tab bar, home hero, and component labels in English because plain `String` values rendered by `Text(variable)` do not resolve through the String Catalog.

### 2026-06-16
**Category:** Build
**Rule:** Under Swift 6 default MainActor isolation, a `Bundle` subclass used for runtime language override must be `nonisolated final class`, and associated-object storage it uses should be `nonisolated(unsafe)`.
**Why:** The localized bundle override first failed to build because its implicit initializer isolation did not match `Bundle`'s nonisolated designated initializers.

### 2026-06-18
**Category:** Build
**Rule:** In `@MainActor @Observable` reference types, private task handles cancelled from `deinit` should be `@ObservationIgnored` and `nonisolated(unsafe)` when they are only cancellation tokens.
**Why:** PR #61's `StoreManager` build failed under Swift 6 because `deinit` tried to read a main actor-isolated `transactionListenerTask`; plain `nonisolated` then failed under the Observation macro for a mutable stored property.

### 2026-06-18
**Category:** Build
**Rule:** In file-system-synchronized Xcode targets, avoid adding a Swift file with the same basename as an existing Swift file even if the type name differs, because Swift localized strings extraction can emit duplicate `*.stringsdata` outputs.
**Why:** PR #61 renamed the draft StoreKit paywall type but left the file as `Payments/PaywallView.swift`, causing a duplicate `PaywallView.stringsdata` build output alongside `Features/Profile/PaywallView.swift`.

### 2026-06-18
**Category:** Test
**Rule:** If `simctl bootstatus` reaches a terminal failure or `simctl install/launch` hangs during deadline smoke testing, switch to a fresh simulator or erase the runtime before continuing the smoke.
**Why:** A D7 Gate A iPhone 17 simulator boot reached a failed terminal bootstatus and subsequent install/launch hung, blocking manual analytics flow verification.

### 2026-06-14
**Category:** Test
**Rule:** If `xcodebuild test` reaches "Testing started" then hangs at "waiting for workers to materialize", restart the target simulator and rerun with a fresh derived-data path before treating it as an app test failure.
**Why:** A focused ResumeDiagnosis test build compiled successfully, but the simulator test host wedged during worker launch and had to be interrupted.

### 2026-06-12
**Category:** Build
**Rule:** When adding flexible Swift `Codable` decoders with multiple possible keys, decode each throwing candidate into local optionals before nil-coalescing and keep custom decoding-key enums separate from synthesized encode keys.
**Why:** A backend-diagnosis decoder patch failed to compile because throwing `decodeIfPresent` calls were chained inside `??`, one nested type referenced a missing decoding-key enum, and a custom key enum name collided with Codable synthesis expectations.

### 2026-06-12
**Category:** Test
**Rule:** In this project, add new Swift test files to the explicit Xcode test target in `project.pbxproj`; do not trust a focused `xcodebuild` run that reports success with 0 executed tests.
**Why:** `ResumeDiagnosisViewModelTests.swift` existed on disk, but the focused diagnosis test command initially ran zero tests until the PBX file and build phase entries were added.

### 2026-06-12
**Category:** UX
**Rule:** Submit Package must generate a reviewable draft first, then save to Me only after the user explicitly confirms; do not mark the application applied during package creation.
**Why:** The package flow was persisting too early and could miss the job link or saved cover letter context, leaving users without a reliable Me-tab package to export or submit from.

### 2026-06-12
**Category:** Build
**Rule:** Before Xcode builds in this file-system synchronized project, move untracked duplicate `* 2.swift` artifacts out of app and test source folders because Xcode will compile them automatically.
**Why:** A focused iPhone 17 test build failed with `Invalid redeclaration of 'JWTDecoder'` because the untracked `JWTDecoder 2.swift` file was auto-included alongside the tracked source.

### 2026-06-12
**Category:** Build
**Rule:** Under project-wide default MainActor isolation, do not wrap a mutable helper struct inside an actor unless the helper's methods are explicitly nonisolated; put the mutable storage directly in the actor or the actor will fail to call the helper synchronously.
**Why:** A PR #56 cache-race remediation first introduced `OptimizationDetailCacheActor` that delegated to `OptimizationDetailCache`, but Swift 6 treated the helper's methods as MainActor-isolated and the build failed.

### 2026-06-11
**Category:** UX
**Rule:** App Store screenshot claims must map to reachable in-app product surfaces, even when the screenshot itself is generated by launch-argument-only marketing views.
**Why:** The ATS screenshots existed only in `MarketingScreenshotView`, while the normal Optimized flow had only a compact score card; smoke testing made the live product feel inconsistent with the submission assets until a normal ATS insight panel was added.

### 2026-06-11
**Category:** UX
**Rule:** Submit Package must not disable the primary action solely because backend/job parsing missed company or role context; allow submission with visible fallback copy and safe placeholders.
**Why:** A real-device smoke showed no submit/download/application network calls after tapping Submit Package. The sheet's `canSubmit` required `companyName`, but the live optimization detail can omit company, so the user saw a non-working flow with no actionable explanation.

### 2026-06-11
**Category:** PDF
**Rule:** PDF export and Submit Package must not depend solely on `/api/download`; after WKWebView or backend download failure, generate a valid local text-layer PDF from loaded optimization sections and contact data.
**Why:** A real-device smoke showed both Preview & Export PDF and Submit Package failing because Submit Package calls the same PDF download path first. The backend fallback returned a non-usable/invalid response, so the shared PDF dependency blocked both flows.

### 2026-06-10
**Category:** Build
**Rule:** Before running local `xcodebuild` in a fresh worktree, copy `Secrets.xcconfig.template` to the gitignored `Secrets.xcconfig`; the project references that file as a base configuration and the build fails before compilation if it is missing.
**Why:** A PR update verification build failed with "Unable to open base configuration reference file 'Secrets.xcconfig'" until the ignored local config file was created from the committed template.

### 2026-06-09
**Category:** API
**Rule:** iOS `Codable`-style request bodies use snake_case keys by default; Next.js backend destructuring uses camelCase. Always add both aliases (`jobTitle || job_title`, `company || company_name`) on the backend side — fixing one end is fragile since web clients also call the same route.
**Why:** `POST /api/v1/applications` validated against `jobTitle`/`company` (camelCase) while iOS sent `job_title`/`company_name` (snake_case). The backend saw all fields as `undefined` and returned 400 "Missing required fields", silently failing every Submit Package call. Smoke test logs revealed the mismatch. Fix: destructure both forms on the backend and merge them before validation.

### 2026-06-09
**Category:** Build
**Rule:** A Run Script phase that modifies the generated Info.plist via PlistBuddy MUST declare `$(TARGET_BUILD_DIR)/$(INFOPLIST_PATH)` as an `inputPath` AND a sentinel stamp file (e.g. `$(DERIVED_FILE_DIR)/inject-runtime-config.stamp`) as its `outputPath`; without the inputPath, Xcode's parallel build system schedules `ProcessInfoPlistFile` AFTER the script, silently overwriting every custom key the script injects.
**Why:** `ProcessInfoPlistFile` (the `GENERATE_INFOPLIST_FILE = YES` plist generation step) ran at log line 52 while the script ran at log line 48 on a parallel build. The script succeeded, the build succeeded, but the generated plist wiped `API_BASE_URL`, `POSTHOG_API_KEY`, and `POSTHOG_HOST` before code signing. Adding the Info.plist as an `inputPath` creates an explicit dependency edge that forces `ProcessInfoPlistFile` to complete first. Adding the stamp file as `outputPath` satisfies Xcode's new build system requirement that mutable-output scripts also declare a virtual output node.

### 2026-06-04
**Category:** Build
**Rule:** When `xcodebuild test` uses a `-derivedDataPath` that contains a stale build without custom Info.plist keys, the "Inject Runtime Config" script will not re-run unless you first `rm -rf` that derived data path; always do a clean build after applying the runtime config patch to avoid a confusing runtime `preconditionFailure` crash that looks like a code bug.
**Why:** After applying the Inject Runtime Config patch, the first test run used stale derived data. The stale Info.plist lacked `API_BASE_URL`, causing a runtime crash (`Fatal error: Missing or invalid API_BASE_URL in Info.plist`) and `** TEST FAILED **` even though the build settings were correct. A clean `rm -rf /tmp/derived && xcodebuild test` resolved it immediately.

### 2026-06-03
**Category:** Build
**Rule:** `INFOPLIST_KEY_*` build settings only inject predefined system keys (NSCamera, UILaunch, etc.) into a generated Info.plist — arbitrary custom keys like `POSTHOG_API_KEY` are silently omitted. Use a Run Script build phase with PlistBuddy to inject custom Info.plist keys after GENERATE_INFOPLIST_FILE runs.
**Why:** The POSTHOG_API_KEY build setting appeared correctly in `-showBuildSettings` output but never reached the app's Info.plist, silently disabling all analytics. Xcode 26.5 confirmed: custom INFOPLIST_KEY_* values are dropped.

### 2026-06-03
**Category:** Build
**Rule:** When GENERATE_INFOPLIST_FILE=YES is active and a project uses `fileSystemSynchronizedGroups`, do NOT place a file named `Info.plist` in the app source directory — the auto-sync mechanism picks it up as a resource AND the build system processes it as the INFOPLIST_FILE, producing a "Multiple commands produce" conflict.
**Why:** Creating Info.plist in the app folder triggered two build commands writing to the same output path; the file system synchronized group auto-includes all files in the folder without needing explicit project references.

### 2026-06-02
**Category:** SwiftUI
**Rule:** When chaining throwing decoder helpers with nil-coalescing, assign each `try` result to local optional values before using `??`.
**Why:** A focused build failed because Swift does not allow `try` directly to the right of a non-assignment `??` expression in the ATS blocker decoder.

### 2026-06-02
**Category:** Test
**Rule:** In Swift XCTest, avoid asserting arrays of tuples directly and keep string fixtures exactly aligned with expected parsed output.
**Why:** The first Phase 2 focused test run failed first on tuple-array equality, then on a cover-letter fixture missing the comma expected by the assertion; element-wise tuple assertions and matching fixtures made the test intent clear.

### 2026-06-02
**Category:** Test
**Rule:** Test spies that construct MainActor-isolated app DTOs under Swift 6 should be `@MainActor` when used from `@MainActor` XCTest classes.
**Why:** A manual-edit test spy initialized `ATSRescanResponse` from a nonisolated helper context, causing the focused test build to fail with a MainActor-isolated initializer error until the spy classes were actor-bound.

### 2026-06-01
**Category:** Build
**Rule:** If simulator codesign fails with "resource fork, Finder information, or similar detritus not allowed" inside `.derivedData`, clear extended attributes from DerivedData before changing source code.
**Why:** A verification build compiled and linked successfully but failed when codesigning the generated simulator `.app` because local DerivedData carried disallowed filesystem metadata.

### 2026-06-01
**Category:** Build
**Rule:** Under Swift 6 default MainActor isolation, do not add nonisolated JSON encoding helpers for app models unless the model conformance is explicitly safe from that isolation context.
**Why:** A design assignment helper tried to encode `DesignCustomization` from a nonisolated static function, causing the build to fail with a MainActor-isolated `Encodable` conformance error.

### 2026-06-01
**Category:** Test
**Rule:** In a `@MainActor` XCTest class, every test function that creates or accesses an `@Observable @MainActor` object must be declared `async` — even when the test body contains no `await` expressions.
**Why:** XCTest dispatches synchronous `@MainActor` test methods via the Objective-C runtime, bypassing Swift's actor isolation. This causes the `@Observable` observation registrar to see a stack-allocated pointer freed from the wrong context, producing `malloc: *** error for object 0x7ffd...: pointer being freed was not allocated` and crashing the test runner. Making the function `async` forces XCTest to use the Swift Concurrency path, which correctly enforces `@MainActor` isolation. This affected `ExpertReportParsingTests` (22 tests), `OptimizedResumeViewModelTests` (2 sync tests), and `RuntimeServicesTests` (2 sync tests) on iOS 26.3.1 / Xcode beta.

### 2026-05-31
**Category:** Git
**Rule:** When using `git diff -G` for literal parentheses, prefer a character class such as `-G'print[(]'` instead of backslash-heavy shell quoting.
**Why:** A malformed diff regex failed with "parentheses not balanced" during PR QA.

### 2026-05-31
**Category:** Build
**Rule:** Under Swift 6 default MainActor isolation, pure enum metadata used by nonisolated helpers must be marked `nonisolated`, and Codable persistence helpers should stay actor-isolated unless they truly need cross-actor access.
**Why:** PR #36 failed to build because a nonisolated export-completion loader decoded a MainActor-isolated Codable type, and a nonisolated analytics payload helper read MainActor-isolated computed properties.

### 2026-05-31
**Category:** SwiftUI
**Rule:** When pattern-matching a conditionally cast error, match the optional enum case (`case .serverError(...)?`) or unwrap before switching.
**Why:** PR #36's export error handling used a non-optional enum pattern against `error as? APIClientError`, causing a Swift compile failure.

### 2026-05-28
**Category:** Build
**Rule:** For launch-argument screenshot captures, verify the raw simulator PNG after each launch; manual `simctl launch` can leave the app on the generated launch screen even when XcodeBuildMCP `build_run_sim` renders correctly.
**Why:** rb-aso-002 initially produced blank white raw screenshots from manual `simctl launch`; using the Build iOS Apps plugin launch before each capture produced the correct SwiftUI screenshot views.

### 2026-05-26
**Category:** UX
**Rule:** Expert asset workflows must say where the asset was saved and save to an application report when an application is linked.
**Why:** Cover Letter could report “saved” while the top-level Expert tab had no application context, leaving users unable to find the asset from Me.

### 2026-05-26
**Category:** API
**Rule:** iOS optimize uploads should store resume/job inputs first and run heavy AI optimization in the dedicated optimize route, with URL scraping bounded by server timeouts.
**Why:** Live LinkedIn job URL scraping plus PDF parsing plus AI optimization could exceed the deployment function window and surface raw `FUNCTION_INVOCATION_TIMEOUT`.

### 2026-05-26
**Category:** UX
**Rule:** Never block the optimized resume preview on the optimization-detail section fetch when the render-preview endpoint can render from the optimization ID.
**Why:** Gating the whole preview behind `loadSections` left users stuck on “Loading resume…” whenever the detail route was slow, empty, or failing, even though backend preview rendering could still produce the resume.

### 2026-05-25
**Category:** Template
**Rule:** Load the current design assignment only as an initial/apply/undo synchronization step, never as part of every category change.
**Why:** Reloading assignment inside `loadTemplates` reset `activeCategory` back to the already-applied Traditional template whenever the user tapped Modern, Creative, or Corporate.

### 2026-05-25
**Category:** UX
**Rule:** Resume previews with loaded sections must paint local HTML immediately and let backend design rendering update the web view asynchronously.
**Why:** Blocking the entire optimized preview on repeated backend render-preview calls made loading feel slow even though optimization and section fetches were already complete.

### 2026-05-25
**Category:** Test
**Rule:** After editing Swift test doubles, confirm every async protocol method explicitly returns the constructed DTO before running the full simulator suite.
**Why:** A spy `currentAssignment` method built a `DesignAssignmentDTO` without `return`, causing the test target to fail compilation.

### 2026-05-25
**Category:** Resume Output
**Rule:** Optimized resume preview fallbacks must render real contact data from the optimization detail and must never fabricate placeholder name, email, phone, or profile values.
**Why:** The iOS local HTML fallback hardcoded `Your Name` and `email@example.com`, making optimized resumes look like they lost the candidate's identity even when sections existed.

### 2026-05-25
**Category:** Template
**Rule:** Design preview/export rendering must resolve backend template UUIDs to template category/slug/default config before selecting a visual layout.
**Why:** iOS sends `template.id`, but the backend renderer branched on slug-like strings, so traditional, modern, creative, and corporate templates collapsed into the same preview style.

### 2026-05-25
**Category:** API
**Rule:** Force refreshes after server-side Expert or design apply must bypass optimization detail caches and reload current assignment/style state.
**Why:** Expert apply and design apply could succeed on the server while iOS continued showing stale sections, stale ATS score, or the previous template assignment.

### 2026-05-24
**Category:** API
**Rule:** When iOS can extract readable resume text, send it with the upload and let the backend use it as a parser fallback instead of treating PDF parser failures as terminal.
**Why:** Some live PDFs are readable by PDFKit on device but still fail backend parsing; without a `resumeText` fallback the user sees a 422 and optimization cannot continue.

### 2026-05-24
**Category:** API
**Rule:** Confirm backend JSON field casing from the live route before wiring an iOS request body.
**Why:** Design Apply posted `template_id`, but the backend assignment route required `templateId`, causing live 400 responses.

### 2026-05-24
**Category:** Build
**Rule:** After merging a PR, fetch and pull `main` in the local Xcode working copy before rebuilding, then confirm Xcode's branch popover shows `main`.
**Why:** The app was rebuilt from local `main` while it was still two commits behind `origin/main`, so the installed binary still contained code removed by the merged PR.

### 2026-06-26
**Category:** API
**Rule:** Non-idempotent apply mutations must use a long timeout and recover timeout/already-applied responses by reloading server state before surfacing an error.
**Why:** Real-device smoke showed optimization review apply could time out after the server had already applied changes; retry then returned "This review has already been applied" and stranded the user instead of opening the optimized resume.

### 2026-05-24
**Category:** PDF
**Rule:** For live optimize uploads, send a backend-readable text-layer PDF generated from iOS-extracted text instead of trusting the original PDF internals.
**Why:** PDFKit could read selected PDFs locally, but the backend `pdfjs-dist` parser still returned 422 for some device-selected PDFs.

### 2026-05-24
**Category:** API
**Rule:** Do not auto-load nonessential audit/history endpoints on screen open when the primary user flow can work without them; load them lazily or use the stable fallback action.
**Why:** `/api/v1/styles/history` returned 500 on device and made the app look broken even though templates, preview rendering, and design apply were working.

### 2026-05-24
**Category:** PDF
**Rule:** Validate that selected PDFs contain extractable text before upload so scanned/image-only files fail locally with clear guidance.
**Why:** The live upload endpoint rejected the user's selected PDF with 422 after upload; local PDFKit preflight gives faster, clearer feedback and avoids a failed optimize attempt.

### 2026-05-24
**Category:** Build
**Rule:** Pure helper APIs used from URLSession/background tasks should be explicitly `nonisolated` under Swift 6 when the surrounding app uses `@MainActor` heavily.
**Why:** The first build after adding upload preflight helpers failed because Swift treated helper calls as main actor-isolated from a detached task and synchronous error formatter.

### 2026-05-24
**Category:** API
**Rule:** Runtime service defaults must always resolve to live services; mocks are allowed only through explicit test or preview injection.
**Why:** Global mock flags let `mock-opt-001` and placeholder HTML enter user-facing flows, which then produced live backend UUID errors and made the app look broken after a rebuild.

### 2026-05-20
**Category:** SwiftUI
**Rule:** Place `.navigationDestination(isPresented:)` on the `ZStack` or `ScrollView` inside the enclosing `NavigationStack` — NOT on a `List` or a nested subview inside a `List`.
**Why:** When attached to a `List`, SwiftUI may silently fail to navigate or emit "outside NavigationStack" runtime warnings. Moving the modifier to the outermost container inside the `NavigationStack` (e.g., the `ZStack` wrapping the `List`) resolves this.

### 2026-05-20
**Category:** API
**Rule:** When surfacing API errors in UI banners, pattern-match `APIClientError.serverError(_, let message)` and display `message` directly — not `error.localizedDescription` (which wraps it in "Server error (500): …" prefix).
**Why:** The `localizedDescription` for `serverError` includes the status code prefix, which is noise for end users. The raw `message` from the server is more actionable and was already extracted from the JSON `error` field.

### 2026-05-20
**Category:** SwiftUI
**Rule:** When a `View` has a custom `init`, all callback properties (`var onSwitchTab: (Tab) -> Void`) must be assigned in the `init` body — they are NOT auto-synthesized. Forgetting this causes the default `{ _ in }` to be used even when a non-default is passed.
**Why:** Swift's memberwise init is suppressed when a custom `init` exists. All stored properties including closure callbacks must be explicitly set.

### 2026-05-18
**Category:** API
**Rule:** Never write hand-crafted PDF byte strings with XRef offsets — the offsets will be wrong and the backend pdf-parse will throw "bad XRef entry" → 422. Use `UIGraphicsPDFRenderer` to generate mock PDFs in iOS, and use `pdfjs-dist` (not `pdf-parse`) on the backend.
**Why:** `MockResumeLibraryService.downloadResumePDF` had a minimal PDF string where object 2 was declared at offset 58 but actually started at offset 52 (and similar drift for obj 3 and startxref). This is impossible to get right by eye. `UIGraphicsPDFRenderer` generates valid PDFs automatically. On the backend, `pdf-parse` v1.1.1 uses pdf.js v1.9.426 which has no XRef recovery; `pdfjs-dist` v5 falls back to a full linear scan.

### 2026-05-18
**Category:** SwiftUI
**Rule:** Never call `onSelect` or any selection callback from a Cancel button in a sheet. Use `@Environment(\.dismiss)` instead.
**Why:** `SavedResumePickerSheet` Cancel was calling `onSelect(URL(fileURLWithPath: "/dev/null"), "")`, which set `selectedResumeURL` to `/dev/null` and `selectedResumeName` to empty string. The optimize flow then tried to read `/dev/null` and iOS returned "The file 'null' couldn't be opened because you don't have permission to view it."

### 2026-05-18
**Category:** SwiftUI
**Rule:** Check `someStringOptional?.isEmpty == false` (not `!= nil`) when a non-empty string is required to guard a UI state.
**Why:** An empty string `""` passes `!= nil`. When `selectedResumeName = ""`, the step-1 card showed a blue checkmark and `canOptimize` was true, letting the user hit Optimize with no real file selected.

### 2026-05-13
**Category:** SwiftUI
**Rule:** Always use `@Observable` + `@MainActor` for ViewModels, never `ObservableObject`/`@Published` — the project is on Swift Observation (iOS 17+).
**Why:** This project uses Swift 6 + the Observation framework. Using `ObservableObject` will cause build errors and is inconsistent with the existing codebase.

### 2026-05-13
**Category:** SwiftUI
**Rule:** New screens and features go in `Features/V2/` — never in the top-level `Features/` folder.
**Why:** The project is in the middle of a V2 migration. The old `Features/` folder is legacy. Extending it would create confusion and drift.

### 2026-05-13
**Category:** Build
**Rule:** Swift 6 strict concurrency is enabled. Every new type must be either `@MainActor`-bound or marked `Sendable`. Missing conformances will fail the build.
**Why:** The project sets SWIFT_VERSION = 6.0. Concurrency violations are build errors, not warnings.

### 2026-05-13
**Category:** API
**Rule:** Never hardcode API URLs in source code. Always use the `Endpoint` enum in `Core/API/Endpoints.swift` via `APIClient`.
**Why:** The API base URL is configured via the `API_BASE_URL` Info.plist key to support different environments. Hardcoding breaks this.

### 2026-05-13
**Category:** Build
**Rule:** Do not add Swift Package Manager dependencies without explicit approval. The project uses only system frameworks.
**Why:** There is no Package.swift in this project. Adding SPM packages requires Xcode project changes and team sign-off.
### 2026-07-14
**Category:** Repository navigation
**Rule:** Resolve source paths with `rg --files` before opening files in this repository; the filesystem source root is `ResumeBuilder IOS APP/`, not the Xcode product name `ResumeBuilder/`.
**Why:** Story 3 inspection initially used logical Xcode paths and failed to find the files, creating an avoidable tool round trip.

### 2026-07-14
**Category:** Simulator testing
**Rule:** When multiple simulator runtimes contain a device with the same name, target the already-booted simulator by UDID instead of using `destination name=...`.
**Why:** Story 3's focused test built successfully but stalled before launching tests because `name=iPhone 17` was ambiguous across installed iOS runtimes.

### 2026-07-14
**Category:** Xcode testing
**Rule:** Reuse a built test bundle only with a simulator on the same runtime; switching an existing DerivedData directory from iOS 26.5 to 26.3 can force a new thinned asset compile that stalls in `actool`.
**Why:** Story 3's retry targeted the older booted iPhone 17 runtime with a 26.5-derived bundle and hung rebuilding device-thinned assets; using the exact 26.5 simulator with `test-without-building` avoids that mismatch.

### 2026-07-14
**Category:** Simulator testing
**Rule:** If an exact-UDID `test-without-building` never starts XCTest and `simctl bootstatus` also stops responding, restart the simulator fleet before retrying.
**Why:** Story 3's already-built focused bundle could not launch on the booted iPhone SE because CoreSimulator was wedged, not because the test binary failed.

### 2026-07-14
**Category:** Swift concurrency tests
**Rule:** Read actor-isolated values into a local variable before passing them to XCTest assertion autoclosures.
**Why:** `XCTAssertNil(await actor.value)` is invalid because XCTest autoclosures are synchronous and do not support `await`.

### 2026-07-14
**Category:** Shared validation
**Rule:** When replacing an input-readiness Boolean with a shared policy, search every derived UI state—not only the submit button and API guard—and route all completion/progress state through the policy.
**Why:** Story 4 initially updated Home cards and submission but left `HomeActivationState` deriving job readiness from raw nonempty input, which could mark an invalid job as complete.

### 2026-07-14
**Category:** Shell commands
**Rule:** Prefer separate command invocations when reading multiple paths containing spaces; avoid composing long, mixed-quote shell commands.
**Why:** Story 5 inspection used an unmatched quote in a combined read command, causing an avoidable interruption before any source changes occurred.

### 2026-07-14
**Category:** Simulator testing
**Rule:** Re-read Xcode's available destinations at the start of each story instead of carrying a simulator UDID forward from an earlier story.
**Why:** Story 5's first red-test attempt used an iPhone 17 identifier that Xcode had replaced, so destination resolution failed before compilation.

### 2026-07-14
**Category:** Xcode test targets
**Rule:** After adding a test file, verify it is explicitly present in the test target's group and Sources build phase; treat “Executed 0 tests” as a failed verification, never a pass.
**Why:** The test folder is a manual PBX group, so Story 5's new file was not auto-enrolled and the first focused invocation ran no fixtures.

### 2026-07-14
**Category:** SwiftUI cleanup
**Rule:** When moving derived display data into a view model, replace conditional value bindings with Boolean presence checks if the bound model is no longer read.
**Why:** Story 5 moved the review footer count behind `selectableGroupCount` but initially left an unused `env` binding, producing a new compiler warning.

### 2026-07-14
**Category:** Release builds
**Rule:** For this project’s first optimized simulator build, use direct `xcodebuild` when the XcodeBuildMCP call approaches its fixed 300-second tool timeout.
**Why:** Story 5's Release build produced no source error but the MCP transport timed out before returning a result, so the run could not be counted as verification.

### 2026-07-14
**Category:** Optimized résumé UX
**Rule:** Keep the rendered optimized résumé ahead of supporting insight and diagnosis panels so the primary deliverable is visible in the initial viewport.
**Why:** The optimization and preview APIs were healthy, but placing the document after the full analysis stack made a successfully rendered résumé appear missing until the user scrolled twice.

### 2026-07-14
**Category:** Simulator tooling
**Rule:** Use XcodeBuildMCP's individual UI actions unless the current `batch` schema has been inspected; its steps are action records, not nested tool-and-arguments objects.
**Why:** A smallest-screen smoke step used an assumed batch shape and failed validation before interacting with the simulator.

### 2026-07-14
**Category:** GitHub API updates
**Rule:** When building a JSON object from a raw string in `jq`, parenthesize string concatenation inside the object value: `{body: (. + $addition)}`.
**Why:** The first PR-body update used `{body: . + ...}`, which failed `jq` parsing and sent no update to GitHub.

### 2026-07-14
**Category:** SwiftUI
**Rule:** Do not construct an `@Observable` screen model inline inside a navigation destination; give the destination a stable `@State` owner for the model.
**Why:** A parent refresh replaced `OptimizationReviewViewModel` after its GET completed, discarding the loaded review and leaving the physical app on a blank Optimization Review screen.

### 2026-07-20
**Category:** Analytics / measurement contracts
**Rule:** When a release renames or removes an analytics event, re-derive the baseline on the successor event before comparing against it. Check where the successor is emitted relative to any auth or feature guard — an event behind a sign-in guard measures a strictly smaller population than a pre-auth one.
**Why:** The activation-cliff baseline (12.5%) was computed on the legacy `resume_uploaded`, whose call site 1.4.3 removed. Its designated successor `resume_upload_succeeded` fires after the sign-in guard (`TailorViewModel.swift:146` vs `:172`), so it is unreachable for guests — 1 of 10 clean file-selectors ever emitted it. Reading the post-1.4.3 cohort against the old baseline would have shown a large "win" that was pure denominator substitution, on the exact metric meant to judge a guest-conversion fix. The guest-reachable equivalent is `resume_file_selected` (10.0%, 1/10).

### 2026-07-20
**Category:** Analytics / cohort hygiene
**Rule:** Verify `is_internal_tester` actually resolves true on Debug and TestFlight builds; do not assume the classifier works because the rule exists in the contract.
**Why:** The pre-release 1.4.3 physical-gate session (person `c7494f9d`) reported `is_internal_tester = false`. That session was a 10-open / 0-select picker loop, so miscounting it would not merely add noise — it would drag the clean picker→select rate toward zero on a ~20-person sample.

---

**Date:** 2026-07-21
**Category:** General
**Rule:** Before "adding" a missing analytics property, check whether the property already exists in code and simply has not shipped — compare the blame date of the property against the version actually in users' hands, not against the current HEAD.
**Why:** WP-52 was scoped from a PostHog read showing 57 occurrences of `save_failed` / `optimization_apply_failed` / `optimization_state_recovery_failed` with zero error detail, and the task was written as "add `reason` and `error_code` to each." But `error_code` was already present and populated on all three (`AnalyticsService.swift`, added 2026-07-18 in 31b73b6). Both facts were true: the code has `error_code`, and the live events lack it, because 31b73b6 first ships in 1.4.4 (14) which is still in App Store review — every build in the field is 1.4.3 (13) or older. Re-adding it would have been a no-op dressed up as a fix. Only `reason` was genuinely missing. A "the data says X but the code says Y" contradiction is usually a time-skew between the two, not an error in either; resolve it with `git log -L` on the property line plus `git merge-base --is-ancestor <commit> <version-bump>` before writing code.

---

**Date:** 2026-07-21
**Category:** General
**Rule:** `FitCheckViewModelTests` asserts English UI copy, so it fails whenever the simulator is left in Hebrew from a prior HE smoke — always pass `-testLanguage en -testRegion US` for the canonical suite run, and treat a locale-shaped failure as a stale simulator, not a regression.
**Why:** The first 1.4.5 suite run showed 2 failures in `FitCheckViewModelTests`, both comparing a Hebrew string against an English literal (`"התחבר תחילה."` vs `"Please sign in first."`). The simulator had been left in HE by an earlier smoke test. Re-running the same tests with `-testLanguage en` passed 24/24. The tests hardcode localized copy instead of comparing against `NSLocalizedString`, which makes them locale-fragile; worth fixing separately, but the immediate rule is to pin the language on every suite invocation so results are comparable across runs.

**Date:** 2026-08-05
**Category:** Git
**Rule:** "Is this branch's work already in `main`?" cannot be answered by `git log main..branch` or `git diff main...branch` once the PR was squash-merged. The squash rewrites the hash, so the local ref still looks unmerged, and the three-dot diff reports what the branch added since the merge base — which is non-empty for landed work too. Answer it by content: take a distinctive symbol the branch introduces and run `git grep <symbol> origin/main`.
**Why:** WP-69 was scoped from a board reading of "13 stranded branches" that implied 13 pieces of lost work. Twelve were already in `main`. Both git commands reported deltas for every one of them, which is exactly what a genuinely unlanded branch looks like. Also check `gh pr list` before calling anything stranded — four of the thirteen already had open PRs.

**Date:** 2026-08-05
**Category:** iOS / StoreKit
**Rule:** Never spend a one-shot claim before the thing it is claiming for is known to have happened. `requestReview()` returns nothing and iOS may silently decline, so writing the per-version keychain claim before the call means a single suppressed presentation permanently costs that user their only prompt. Related: a TestFlight build cannot verify the review prompt at all — `resolveInternalTester` returns true for `sandboxReceipt`, and the gate excludes internal testers by design, so the walk must run on the App Store build.
**Why:** Twelve days live with the prompt shipped and zero ratings. The gate at `ReviewPromptGate.swift:57` claims first and calls `requestReview()` second, from `.sheet(onDismiss:)` — during the share sheet's teardown, which is one of the documented conditions under which StoreKit declines to present. Before fixing it, read `app_store_review_requested` on the live version: if it is zero the prompt was never attempted and the problem is the funnel, not the gate.

**Date:** 2026-08-09
**Category:** Test
**Rule:** To smoke a screen behind the optimization gate without an account, seed the simulator's `UserDefaults` directly: `xcrun simctl spawn <udid> defaults write <bundle-id> latest_optimization_id -string "smoke-opt-1"`, plus `defaults write <bundle-id> <key> -data <hex>` for any `Codable` record the screen reads, then launch with `--smoke-open-optimized-tab`. The preview pane shows its signed-out error, but every locally-derived affordance renders for real.
**Why:** Story 2 of the export-package work changed the Optimized bottom bar, whose copy branches on `appState.submitPackageRecord(for:)`. `--smoke-open-optimized-tab` alone only selects the tab — with no `latestOptimizationId` the tab is the locked teaser, so the changed UI was unreachable. Seeding the record twice (once populated, once deleted) captured both copy branches on device in two launches. The bundle id is `Resumebuilder-IOS.ResumeBuilder-IOS-APP`, which is not the `com.resumely.*` id a first guess reaches for; read it from the built `Info.plist` with PlistBuddy rather than guessing.
**Clean up afterwards — this is the part that bites.** The XCTest host *is* the app, so it shares that defaults domain: a leftover `latest_optimization_id` failed `FirstSessionJourneyTests.testLateRecoverySuccessDoesNotRestoreOptimizationAfterSignOut` and `RuntimeServicesTests.testBootstrapClearsPersistedMockOptimizationId` on the very next full run, both asserting nil and both reading back `"smoke-opt-1"`. Two red tests with no code change between runs, in files nowhere near the diff. `defaults delete` every seeded key before the next suite run, and if a suite fails on a state assertion right after a seeded smoke, suspect the seed before the diff.

---

**Date:** 2026-10-19
**Category:** Test
**Rule:** After any `--smoke-he` launch, run `xcrun simctl spawn <udid> defaults delete Resumebuilder-IOS.ResumeBuilder-IOS-APP app_selected_language` before the next test run.
**Why:** `--smoke-he` calls `LocalizationManager.setLanguage(.hebrew)`, which persists `app_selected_language = he` in the app's defaults, and the XCTest host is the app. The next full suite failed 26 English-copy assertions across 6 unrelated files with no code change. A later test resets the key to "en", so reading it after the run shows nothing wrong.

---

**Date:** 2026-10-19
**Category:** Optimized résumé state
**Rule:** After an apply, every score on screen comes from the optimization detail (`ats_score_before/after`). `review.atsPreview` is for the screen BEFORE the apply only. Before shipping any score UI, `grep -rn atsPreview` and check that no post-apply view reads it.
**Why:** The 2026-08-09 rule was applied to the Optimized tab only. When the review content moved onto Resume Diagnosis (2026-08-12), its "Original -> Match" pills came along still reading the projection. On device 2026-10-19 the ring said 67 (stored) and the pills said 45 -> 49 (projected) for the same run. Same bug, second screen, two months later.

---

**Date:** 2026-08-09
**Category:** Optimized résumé state
**Rule:** Treat review scores as projections and optimization-detail scores as authoritative for the saved résumé. A non-idempotent improvement must record completion immediately after server apply, refresh the saved detail directly, and replace its action with visible output.
**Why:** One live run showed 43 as the original, 57 as the review projection, and 64 as the stored result while the screen presented all three. The same résumé accepted three ATS improvement runs because success did not create a durable completion state and the simplified panel omitted the success message.
---

**Date:** 2026-08-04
**Category:** Build
**Rule:** The test target is NOT file-system-synchronized — only the app target is. Every new file in `ResumeBuilder IOS APPTests/` needs four hand-written `project.pbxproj` entries (`PBXFileReference`, `PBXBuildFile ... in Sources`, a child in the `ResumeBuilder IOS APPTests` `PBXGroup`, and a member of the `FDB6C233CB7683E4F80DCDB3 /* Sources */` phase) or it silently never compiles and never runs.
**Why:** 12 of 34 test files had accumulated on disk with zero pbxproj references. The app target uses a `PBXFileSystemSynchronizedRootGroup`, so anything dropped into the app folder auto-enrolls; the test target has an explicit `files` list, so anything dropped into the test folder is invisible. Nothing failed — the suite just reported a smaller number, and "278 passed" read as healthy. Verify a new test by name in the run output (`Test Suite '<Name>'`), never by the fact that the suite is green.

**Date:** 2026-08-04
**Category:** Build
**Rule:** A never-compiled test file will usually fail on actor isolation before it fails on logic, because the app target sets `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and the test target does not. Mark the test class `@MainActor` (the convention in 25 of the enrolled files) rather than touching production isolation.
**Why:** 6 of the 11 files enrolled on 2026-08-04 failed to build purely on `main actor-isolated ... in a synchronous nonisolated context`. Every app type is implicitly `@MainActor`; a bare `final class FooTests: XCTestCase` is nonisolated and cannot touch it. A `@MainActor` class also cannot override the synchronous `tearDown()` — switch it to `override func tearDown() async throws`.

**Date:** 2026-08-04
**Category:** General
**Rule:** Read the total from the `Test Suite 'All tests'` summary line, not the trailing `Executed N tests` line. The implicit test plan shards and runs in parallel, so a tail read reports one shard.
**Why:** Confirmed on the 2026-08-04 enrollment run: `All tests` reported 310 while individual shard lines reported much smaller counts. Also note the run emits two summaries — XCTest (`Test Suite 'All tests'`, 310) and swift-testing (`Test run with 5 tests in 1 suite`, `ResumeOptimizationServiceSwiftTestingTests`). They do not overlap and are not additive into either headline.

**Date:** 2026-08-04
**Category:** Build
**Rule:** SUPERSEDES the 2026-08-04 rule above about hand-writing four pbxproj entries per test file. Both targets are now `PBXFileSystemSynchronizedRootGroup`s — drop a `.swift` file into `ResumeBuilder IOS APPTests/` and it compiles and runs with no `project.pbxproj` edit, and delete it and it un-enrolls the same way. Never hand-add a `PBXFileReference`/`PBXBuildFile` for a test file again; if you find yourself editing `project.pbxproj` to add a test, something has regressed.
**Why:** Twelve files had accumulated unenrolled and the manual sweep that fixed them would have had to run forever. The durable fix is one `PBXFileSystemSynchronizedRootGroup` (`EBBAC22F32DDC2060C87D2CC`) on `ResumeBuilder IOS APPTests`, listed in the test target's `fileSystemSynchronizedGroups`, with the old `PBXGroup` and the explicit `Sources` `files` list deleted. `objectVersion` was already 77, which is what supports it. Verify a conversion like this the reverse way, not the forward way: add a throwaway test file, confirm it appears as `Test Suite '<Name>'` in the run output with zero pbxproj references, then delete it. A passing suite after the conversion only proves nothing broke; the probe is what proves files auto-enroll.

**Date:** 2026-08-04
**Category:** Build
**Rule:** Before diagnosing a suite failure in a worktree, check that `Secrets.xcconfig` holds real values and not the template placeholders. `AppStateRefreshTests.testParallelRefreshAccessTokenCoalescesToSingleTask` fails deterministically with a placeholder `SUPABASE_ANON_KEY` and passes with a real one — it is a live-credential canary, not a unit test.
**Why:** The synchronized-group conversion first reported 313 / 1 skip / 1 failure and the failure reproduced twice, which read exactly like cross-test pollution from the newly-enrolled `ScanViewModelTests` (the control branch was green at 310). It was not. The worktree's gitignored `Secrets.xcconfig` had been created from `Secrets.xcconfig.template` per the 2026-07-23 lesson, so the refresh call failed as a `URLError`; `AppState.shouldSignOutAfterRefreshFailure` correctly returns `false` for `URLError`, the session was never cleared, and `XCTAssertTrue(session == nil || accessToken != "stale")` failed. Copying in the real local `Secrets.xcconfig` made the identical run green. The 2026-07-23 lesson says to create the file from the template — that is enough to *build*, but not enough to run this test. Copy the real one from another worktree when running the full suite.

---

**Date:** 2026-08-14
**Category:** Analytics / measurement contracts
**Rule:** Before instrumenting a step's *entry* event with a property describing the thing the user is about to choose, check that the thing exists yet. `resume_file_picker_opened` fires before any file is picked, so "file type + size on picker opened" can only mean the file already held. Say which one it is in the event's doc comment and in the todo, or the first person to query it will read an empty-hands `"none"` as a missing value.
**Why:** WP-48 S2 asked for file type and size bucket on `resume_file_picker_opened`/`_cancelled`. Taken literally that is unimplementable. The useful reading — describe the résumé held at that moment — is what makes the cancel rate readable at all: empty-handed-to-empty-handed is a genuine drop-off at the upload step, an abandoned replacement is a user who lost nothing, and pooled they cancel out.

**Date:** 2026-08-14
**Category:** Git
**Rule:** A merge commit can carry unresolved conflict markers into `main` with both parents clean. When any `xcodebuild` fails with "The project is damaged and cannot be opened due to a parse error", run `plutil -lint` on `project.pbxproj` and `git grep -l '^<<<<<<< HEAD' HEAD` before suspecting Xcode, your worktree, or your own diff. Resolving a `project.pbxproj` conflict in favour of an older branch re-imports its `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` — carry those forward from the main side, then prove nothing was dropped by diffing the sorted set of `KEY = value;` build-setting lines against the conflicted file.
**Why:** `4df5860` left markers in `project.pbxproj` and `tasks/lessons.md`. `main` had been unbuildable for a day and it read as a local environment problem — the primary checkout failed identically, which is what ruled that out. Taking #141's side wholesale would have regressed 1.4.9 (26) to 1.4.7 (17), the 2026-07-16 trap. Symptom of the same bad merge: the suite jumped 313 → 353 once the file parsed, because test auto-enrollment had been landed-but-inert the whole time.

**Date:** 2026-08-31
**Category:** Parsing
**Rule:** In a `Decodable` initializer, never write `Int(someDouble.rounded())`. The unlabelled `Int(_:)` TRAPS — it kills the process, it does not throw — on a value outside `Int`'s range or on NaN. Use `Int(exactly:)` and treat nil as a missing field. Where the result must be non-optional, either throw a `DecodingError` or clamp in `Double` space BEFORE converting (`min(100, max(0, percent))` handles NaN, because `max(0, .nan)` is 0).
**Why:** PR #178 fixed this in `OptimizeFitGap`; the same line existed at eight more sites in `DomainModels.swift` plus a copy in `FitVerdict.swift`. These decode untrusted network numbers, so a malformed value from the backend was a crash rather than a dropped field. `normalizePercent` was the subtle one: it clamped with `min(100, max(0, Int(percent.rounded())))`, so the clamp ran *after* the conversion and never protected the only input that needed it.

**Date:** 2026-08-31
**Category:** Parsing
**Rule:** In these lenient "try Int, else try Double, else try String" decode chains, the fallback branches only run if each attempt uses `try?`. `decodeIfPresent` THROWS when the key is present but holds the wrong shape — it returns nil only for absent/null. A bare `try decodeIfPresent(Int.self, ...)` on `2.5` or `1e308` aborts the entire decode, so every branch beneath it is dead code.
**Why:** `decodeInt(for:)`, `decodePercent(for:)` and `decodeString(for:)` (in both `DomainModels.swift` and `FitVerdict.swift`), and `ExpertWorkflowApplyResponseDTO.selection_index`, all used a bare `try`. They existed specifically to accept fractional numbers and could never reach that code — the same production break as the fractional `estimated_gain` in #178, hiding in five more decoders. `decodePercent` could not decode the `0.82` it was written for. Verified empirically with a standalone `swift` script rather than by reading; the `Int(exactly:)` fix alone was unreachable dead code until the `try?` change landed.

**Date:** 2026-08-31
**Category:** Parsing
**Rule:** There is now one primitive for this: `Double.safeRoundedInt` (nil when unrepresentable) and `Double.displayPercent` (scales 0...1, clamps 0...100) in `Core/Extensions/Double+SafeInt.swift`. Never write `Int(x.rounded())` again — `grep -rn "Int(.*rounded()"` should only ever match that file's doc comment. Mark such extension members `nonisolated`: the app target sets `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so an unannotated `extension Double` member is main-actor bound and will not compile inside a `Sendable` service.
**Why:** The bug recurred at 26 sites across 10 files precisely because there was no shared primitive; each site re-derived the same broken line. Two of the three fixed batches were found only by grepping after the reported site was fixed.

**Date:** 2026-08-31
**Category:** Parsing
**Rule:** When making one of these sites crash-safe, do NOT also change its scaling. Check whether the site already applied the `value <= 1 ? value * 100 : value` rule and preserve that answer exactly. Sites that scaled get `displayPercent`; sites that did not get `safeRoundedInt`. Sibling fields off the same DTO must agree.
**Why:** Sweeping `displayPercent` over every percentage site silently changed behaviour at four call sites that had never scaled. `ExpertAtsImpactResult.kept/measured` was the dangerous one: it feeds the "this change would lower your match score from %d%% to %d%%" dialog, so scaling would have reported a genuine score of 1.0 as "100%" in a decision the user acts on. Its siblings `before`/`after` render unscaled in `ExpertReportView.pct`, which is what settled the question. Also: a signed delta (`pts`) must never be clamped to 0...100.

**Date:** 2026-09-05
**Category:** Analytics / UX
**Rule:** Keep artifact-ready export milestones backward compatible and report sharing only from the activity controller completion handler, once per presentation.
**Why:** Export completion and “Exported” copy were set before the share sheet appeared; cancellation therefore looked like successful sharing. New callback tests first failed on the missing outcome contract, then drove the repair.

**Date:** 2026-09-05
**Category:** Analytics
**Rule:** Clamp public funnel events to release while retaining person-level tester exclusion across the full query window, and enforce 168-hour maturity per selection rather than only per release.
**Why:** The inherited WP-73 script could admit prerelease QA after a later public event unlocked the build and could count users too young for D7. Its credential-file fallback also contradicted the packet's environment-only contract; reuse required reviewing semantics, not just copying a runnable command.

**Date:** 2026-09-05
**Category:** Testing
**Rule:** A temporary SwiftUI smoke harness must return the environment-dependent View itself, not evaluate its computed subview in a static factory before environment injection.
**Why:** The first synthetic export-card harness exited on launch because the factory evaluated an AppState-dependent card outside the mounted view; the harness was corrected, with no production-code defect inferred.

### 2026-10-19: Screenshot tooling drifted from the renderer

**Rule:** When `MarketingScreenshotSlot` changes its slot count, update `scripts/generate-app-store-screenshots.sh` (the `names` list), and run it once in the same PR. The normalizer and validator take the count from the generator.
**Why:** the renderer went from 10 slots to 5 on 2026-07-20, but the generator still looped 1 to 10. Slots 6 to 10 fall back to `.tailor`, so the run would have produced duplicates and failed validation. Nobody re-ran it, so the June 10-slot set, with the "ATS score" claims and screens the app no longer has, stayed live on the App Store for four months after the copy was fixed in code.

### 2026-10-19: Home's scroll view does not get the tab bar clearance

**Rule:** A bar pinned with `.safeAreaInset(edge: .bottom)` inside `HomeTabView` must pad itself by `Theme.tabBarClearance`. The clearance that `MainTabViewV2` adds does not reach Home's scroll view, which is why Home's content padded 100 by hand.
**Why:** the first pinned "Check my fit" bar sat fully behind the floating tab bar on iPhone SE. The build and all tests passed; only a screenshot showed it.

### 2026-10-19: Screenshot Home's job step without the file picker

**Rule:** Launch a DEBUG build with `--smoke-home-job` and the env var `SIMCTL_CHILD_SMOKE_RESUME_PATH=<pdf on the Mac>`; add `--smoke-job-url <link>` or `--smoke-job-words <n>`. Set the language in the app container's own plist, with the app terminated: `P="$(xcrun simctl get_app_container <udid> <bundle-id> data)/Library/Preferences/<bundle-id>.plist"; xcrun simctl spawn <udid> defaults write "$P" app_selected_language -string he`, and set it back to `en` afterward. (Corrected 2026-10-19: `defaults write <bundle-id> ...` writes a different domain; the container plist kept `en` and the app stayed in English.) Wait about 30 seconds after launch on a slow Mac: at 8 seconds the shot is the loading spinner.
**Why:** the job step only appears after a file is picked, and the picker cannot be driven headless.

### 2026-10-19: A prompt set while the check screen is up is lost

**Rule:** Anything Home presents after a check (alert, dialog, sheet) must wait for the check screen's `onDismiss`, not for `isCheckScreenShown` to turn false. iOS refuses a second presentation while one is up or still animating out.
**Why:** on device, "Save this resume?" logged "Attempt to present … which is already presenting" and never showed. Tests and the simulator passed; only a device log with `OS_ACTIVITY_DT_MODE=YES` (`devicectl device process launch --console`) showed it.


### 2026-10-19: The test target is a synced folder now; the 2026-07-16 pbxproj rule is stale

**Rule:** New files in `ResumeBuilder IOS APPTests/` compile with no `project.pbxproj` edit. The test target is a `PBXFileSystemSynchronizedRootGroup` (`EBBAC22F32DDC2060C87D2CC`), like the app target. Still confirm the red state first: a new test that fails on a missing type proves it is compiled.
**Why:** the 2026-07-16 lesson says a new test file needs 4 manual pbxproj entries. Following it would have added duplicate references. `AIConsentTests.swift` was added with no project change and failed to compile on the missing `AIConsentStore`, which proved the folder is synced.

### 2026-10-24: Payment recovery belongs to the buyer across account changes

**Rule:** Persist pending purchase locks per account, and recheck the active account after an awaited grant verification before publishing its balance or export signal. Subscribe to Transaction.updates independently of unfinished replay.
**Why:** A single saved lock let account B replace A's pending purchase; a late network response could publish A's balance to B. New tests reproduce the overwrite and protect account-specific callbacks. The new checkout also needs the ignored Secrets.xcconfig before Xcode can build; reuse the existing local configuration without printing or committing it.

### 2026-10-24: Keep delivery retry reachable behind a purchase lock

**Rule:** Reopening a locked paywall must retry its unfinished transaction without enabling a new purchase. Preserve the waiting phase and resume the export after a successful grant.
**Why:** A failed offline launch wrote the lock, but the lock then prevented entering buy(), the only place a user-triggered retry existed. Two failing model regressions drive the correction. Also reapply the existing 2026-10-16 smoke-language reset before every subsequent full suite: this session's Hebrew smoke preference caused 27 English-copy assertions to fail until the actual app-container preference was reset.

### 2026-10-31: A real product ID cannot prove the local StoreKit file loaded

**Rule:** A `.storekit` test probe must ask for a product that exists only in that file (`StoreKitTestGate.localOnlyProductID`). `SKTestSession` logging `SKInternalErrorDomain Code=3` means the file is not active, whatever `Product.products` returned.
**Why:** the old probe asked for `resumely.pro.monthly` and skipped when it came back empty. Once the product existed in App Store Connect, the App Store answered, the probe passed with the file not loaded, and `product.purchase` hung on a real purchase. The suite would have gone from 10 skips to a hang. The same read gave a free fact: listing products on a simulator shows what App Store Connect really holds.

### 2026-10-31: Read production before repeating a plan's assumption

**Rule:** Before writing a launch step about existing accounts or the demo account, read the totals. Aggregates only, no emails.
**Why:** the plan said most accounts hold 0 or 1, and the launch page said the demo account needs 3 exports. Production showed 38 of 39 real accounts at 3 (old column default), and the one account with a ledger at 9.

### 2026-10-31: "Run it from Xcode" was never true on the iOS 26.5 simulator

**Rule:** StoreKit Testing does not work on the iOS 26.5 simulator from Xcode either. Run the `StoreKit Tests` scheme on a real device or an iOS 26.0 to 26.2 simulator. Read the daemon's own log before believing a workaround: `xcrun simctl spawn <udid> log show --last 25m --predicate 'process == "storekitd"'`.
**Why:** S2 to S6 told the founder one Xcode run would clear the 10 skips. Nobody had tried it. A run through the Xcode app gave 10 failures and 0 skips, and storekitd logged "is not installed for development". The strict gate is what caught this: the old skip would have hidden it again.

### 2026-11-05: A tab view kept alive never re-runs a plain `.task`

**Rule:** In `MainTabViewV2` every tab stays mounted (ZStack plus opacity), so a plain `.task` or `.onAppear` inside a tab runs once per launch. Tie any server read a tab shows to `.task(id: isActive)`. And when a server reply leaves out a number the UI shows (the unlock reply has no Pro fair-use count), read it again after the write.
**Why:** founder Sandbox test on a real iPhone, 2026-11-03: after a Pro export the Profile plan row kept "0 of N used" until relaunch. `ProfilePlanSection` read credits once at launch, and `authorizeExport` only set the balance. `ExportUsageRefreshTests` reproduces it.

### 2026-11-05: The 402 message may not name a plan (EXD-018)

**Rule:** `APIClientError.paymentRequired` copy names what ran out (PDF downloads), never a plan, "upgrade" or "Premium". Before rewording any payment error, grep the tests for the message and read the decision it cites.
**Why:** the 1.6.0 copy fix first changed it to "Your plan does not include this. See your plan on the Me tab." `testPaymentRequiredCopyNamesTheExportCreditNotAPlan` failed on "plan" and caught it before commit. Shipped text: "You have no PDF downloads left."

### 2026-11-06: Edit Info.plist and Localizable.xcstrings as text, not through a parser
Rewriting `Config/Info.plist` with `plistlib` or `Localizable.xcstrings` with `json.dump` reformats or reorders the whole file (a 13-line change became 152 lines; 140 lines became 5,450). Insert the new block as text at a known anchor, then check it still parses (`plutil -lint`, `json.loads`).

### 2026-11-12: The shared iPhone 17 simulator is set to Hebrew; force English for the suite
**Rule:** Run the suite with `-testLanguage en -testRegion US`. `LocalizationManager` falls back to the device language when nothing is stored, and the iPhone 17 (iOS 26.5) simulator has `AppleLanguages = he`, so uninstalling the app does not reset it. Check with `xcrun simctl spawn <udid> defaults read -g AppleLanguages`. After any `--smoke-he` run, also uninstall the app first: a language the app stored beats `-testLanguage` (same 34 failures came back on 2026-11-12 until `xcrun simctl uninstall`).
**Why:** after a `--smoke-he` run the full suite showed 34 failures, all English strings coming back in Hebrew (`ApplicationPackageBuilderTests`, `CopyClaimsTests`, `DiagnosisScoreStoryTests`). Uninstalling did not help; `-testLanguage en` gave 754 tests, 0 failures.

### 2026-11-12: On the Optimized screen the résumé is a half-page card, not a full page
**Rule:** Keep the résumé first (2026-07-14 rule) but as a card showing the top half of the page, no inner scrolling, with "View full resume" opening the whole page. A full page plus the pinned export bar fills an iPhone, and the score, "See what changed" and next steps are never found. Check the first screen with `--smoke-optimized` (DEBUG harness, fixture data) before changing this layout.
**Why:** tester call 2026-11-12: she did not know the screen scrolls; she found the score and "Improve fit once" only when told. The web view also scrolled itself, so a swipe on the page never moved the screen.

## 2026-11-25: Never disable a Supabase key that a shipped build still uses
Disabling legacy keys (anon + service_role go together) at 11:58 UTC locked every App Store install of 1.6.1 (40) out: token refresh and sign-in got 401, and the app showed a bare "Unauthorized".

Planned rotation (no leak), in this order:
1. Ship a build with the new key. Check the live build with `/usr/libexec/PlistBuddy -c "Print SUPABASE_ANON_KEY"` on its Info.plist.
2. Measure old-build request traffic in Supabase `edge_logs` over a fixed window (for example the last 14 full UTC days).
   - First confirm the user-agent format from one real `edge_logs` row sent by an installed build. On 2026-11-25 it was `ResumeBuilder%20IOS%20APP/40 CFNetwork/...`. Filter on what the logs actually show.
   - The window must be fully retained. Supabase keeps API logs 1 day on Free and 7 days on Pro. If the plan does not cover the window, add a log drain first and wait for it to fill. If no source covers the window, do not disable yet.
   - This counts requests, not installs: one install can send many, and installs not opened in the window send none. Disable only when old-build traffic is near zero, and assume inactive installs on old builds will break when they next open.
3. Move every server-side user of the legacy `service_role` key to a secret key: Edge Functions (`delete_account` reads `SUPABASE_SECRET_KEYS`), the web app's env vars, cron jobs, workers, Database Webhooks, `pg_net` calls, CI and third-party integrations. Also check the repo copy of each Edge Function matches what is deployed.
4. Name the support cutoff date for older builds, and wait until that date before disabling, even if traffic is already near zero. The cutoff covers inactive installs too: if they return after the disable, they must update to regain access.
5. Disable the legacy keys.
6. Recovery: Supabase can re-enable legacy keys if a missed build or server caller loses access.

Leaked key in active use: retire it at once, even if shipped builds stop working, then ship the new-key build as an expedited hotfix. Do not use the recovery step: re-enabling legacy keys also re-enables the leaked service_role key.

## 2026-11-30: Read the review before merging, even when the check turns green
PR #247 was merged in the same command that listed CodeRabbit's new review, which had 2 actionable findings (`store-install-checklist.md` step 4 and the 401 query). A green CodeRabbit check means the review finished, not that it found nothing. After the check turns green, read the new review comments first, and merge only in a separate step when there are none or the founder accepts them.
