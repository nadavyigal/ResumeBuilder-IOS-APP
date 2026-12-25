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

In Claude Code, attach the iOS Simulator tools to watch and tap, but always build and launch with the commands below: the tools' own launch cannot pass the flags. Keep one simulator booted, or replace `booted` with its id.

```bash
xcodebuild -project "ResumeBuilder IOS APP.xcodeproj" -scheme "ResumeBuilder IOS APP" -destination 'generic/platform=iOS Simulator' -derivedDataPath build/verify -quiet build &&
xcrun simctl install booted "build/verify/Build/Products/Debug-iphonesimulator/ResumeBuilder IOS APP.app" &&
xcrun simctl launch --terminate-running-process booted Resumebuilder-IOS.ResumeBuilder-IOS-APP --smoke-en
```

This opens the normal Home and saves English, but only once Home shows. The first launch can take over 20 seconds. Check that Home is in English, then open the screen you want:

```bash
xcrun simctl launch --terminate-running-process booted Resumebuilder-IOS.ResumeBuilder-IOS-APP --smoke-optimized
```

Wait until real content shows (`tasks/lessons.md`, 2026-11-27), then:

```bash
xcrun simctl io booted screenshot build/verify/screen.png
```

DEBUG launch flags. The diagnosis, optimized and paywall ones show made-up data with no sign-in. The Home ones (`--smoke-sample-cv`, `--smoke-linkedin-how`, `--smoke-en`) run the real app with its real server, so submit nothing made up there.

| Flag | Screen |
|---|---|
| `--smoke-diagnosis` | Resume check result |
| `--smoke-diagnosis --smoke-fit` | Fit check after optimizing, before accepting (`OptimizeFitCheckView`). The one before optimizing is `FitCheckView`, opened from Home |
| `--smoke-diagnosis --smoke-confirm` | "Add only if true" sheet |
| `--smoke-optimized` | Optimized resume |
| `--smoke-paywall`, add `--smoke-paywall-sub` | Paywall; a Pro account that reached its monthly limit |
| `--smoke-sample-cv`, `--smoke-linkedin-how` | Home sheets |
| add `--smoke-he` | The same screen in Hebrew |
| `--smoke-en` alone | Normal Home, in English |

The app remembers the last language, and `--smoke-en` works only on Home and its sheets. So for English: launch with `--smoke-en` alone, check that Home is in English, then launch the screen you want with no language flag. For any other screen, tap to it from Home.

## 3. Try to break it
Pick what fits the change:
- Hebrew, then the largest text size, then an iPhone SE size.
- App sent to the background halfway, a double tap on the main button. No connection needs a real iPhone: the simulator has no airplane mode.
- Sign out and in as someone else: nothing from the first account may show.
- Purchases: never a real payment. Run the tests of the `StoreKit Tests` scheme, which uses `StoreKitRequired.xctestplan`, on a real iPhone or an iOS 26.0 to 26.2 simulator. They cannot pass on iOS 26.5 (`tasks/lessons.md`, 2026-10-31); if that is all you have, leave them as a founder step.

## 4. Clean up and report
After any `--smoke-he` run, relaunch once with `--smoke-en` (normal Home) and check the text is English, or the test suite fails later. `scripts/check.sh` also clears it.

Say what you opened, what you did and what it showed, with a screenshot of the changed screen. Name what only a real iPhone can prove (PDF export, payments) and leave it as a founder step. If it did not build, give the error.
