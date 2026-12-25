---
name: verify
description: Check a Resumely iOS change by running the app in the iOS Simulator and trying to break the changed screen. Use before committing or shipping any change a user can see or feel. Not for docs or test-only changes.
---

# Verify (Resumely iOS)

`scripts/check.sh` proves the app builds and the tests pass. This proves the change works.

## 1. Pick the size
- **Small** (copy, one view, one style): the changed screen, English and Hebrew.
- **Normal** (a flow, state, network, purchase): the changed flow end to end, then step 3.
- Already verified this session and nothing relevant changed since? Say so and stop.

## 2. Run it
Needs the gitignored `Secrets.xcconfig`. A new worktree has none: copy the file from the main checkout and never print it.

In Claude Code, use the iOS Simulator tools: attach, build scheme `ResumeBuilder IOS APP`, launch. Anywhere else:

```bash
xcodebuild -project "ResumeBuilder IOS APP.xcodeproj" -scheme "ResumeBuilder IOS APP" -destination 'generic/platform=iOS Simulator' -derivedDataPath build/verify -quiet build
xcrun simctl install booted "build/verify/Build/Products/Debug-iphonesimulator/ResumeBuilder IOS APP.app"
xcrun simctl launch --terminate-running-process booted Resumebuilder-IOS.ResumeBuilder-IOS-APP --smoke-optimized --smoke-en
xcrun simctl io booted screenshot build/verify/screen.png
```

DEBUG launch flags that open a screen with made-up data and no sign-in:

| Flag | Screen |
|---|---|
| `--smoke-diagnosis` | Resume check result |
| `--smoke-diagnosis --smoke-fit` | Fit check before optimizing |
| `--smoke-diagnosis --smoke-confirm` | "Add only if true" sheet |
| `--smoke-optimized` | Optimized resume |
| `--smoke-paywall`, add `--smoke-paywall-sub` | Paywall, subscription view |
| `--smoke-sample-cv`, `--smoke-linkedin-how` | Home sheets |
| add `--smoke-en` or `--smoke-he` | The same screen in that language |

Always pass a language: the app remembers the last one, so a simulator can start in Hebrew. `--smoke-en` alone opens normal Home as a guest. For any other screen, tap to it.

Wait until real content shows before you take a screenshot (`tasks/lessons.md`, 2026-11-27).

## 3. Try to break it
Pick what fits the change:
- Hebrew, then the largest text size, then an iPhone SE size.
- Airplane mode, app sent to the background halfway, a double tap on the main button.
- Sign out and in as someone else: nothing from the first account may show.
- Purchases: never a real payment. Use the StoreKit test plan (`StoreKitRequired.xctestplan`).

## 4. Clean up and report
After any `--smoke-he` run, relaunch once with `--smoke-en` (normal Home) and check the text is English, or the test suite fails later. `scripts/check.sh` also clears it.

Say what you opened, what you did and what it showed, with a screenshot of the changed screen. Name what only a real iPhone can prove (PDF export, payments, push) and leave it as a founder step. If it did not build, give the error.
