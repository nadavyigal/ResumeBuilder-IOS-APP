# Resumely agent work list (2026-12-20)

One list for Codex (code), Grok (research and drafts) and Muse (Meta AI, Instagram and Facebook drafts).
Claude plans, writes the prompts and reviews every output. The founder pastes prompts in and brings output back.
Order: impact on demand first, then the 2027-01-14 model deadline, then cleanup.

## Live state (checked 2026-12-20)

- **App Store:** 1.6.3 live since 2026-12-03 23:42 UTC (public lookup, id 6776752349). US: 0 ratings. IL: 2 ratings.
- **Model deadline (2027-01-14, gpt-4o-mini shuts down):** web #227 "Replace GPT-4o mini defaults with GPT-6 Luna" merged 2026-12-17. On web `main`, `src/lib/model-tiers.ts:34-36` defaults are PLAN `gpt-6.2-sol`, WRITER `gpt-6.1-terra`, FAST `gpt-6-luna`. No `gpt-4o` / `gpt-4.1` default is left in `src/` (only comments and eval price tables). A production deploy exists from 2026-12-19/20, after the merge. **Not verified:** the Vercel production values of `OPENAI_MODEL_*` and `AGENT_SDK_MODEL` (the CLI is not linked in that checkout). An env value set to a retired id would still win over the code default.
- **Billing is ON:** `EXPORT_CREDITS_ENABLED=true` in Vercel production since 2026-11-08 (EXD-041, web PR #210, web `tasks/progress.md:167-176`). iOS exports past the 3 free ones need a pack or Pro; web exports stay free. Kill switch: delete the variable and redeploy. Code gate: `src/lib/export-credits.ts:51`.
- **Demand:** 0 purchases every week 2026-11-07 to 2026-12-04, 0 to 3 arrivals a week (vault, not re-read today).
- **Open PRs:** iOS 9, web 8 (triage below). iOS #259 and #225 now have merge conflicts.

## The one traffic test (recommendation)

**Hebrew App Store listing test**, from the drafts in iOS #258 (`docs/aso/2026-12-aso-sprint.md`), tracked weekly in `docs/aso/2026-12-aso-tracking.csv`.
Why this one: the App Store is the first channel in the Muse kit, Hebrew is where Resumely already has ratings, and the 2026-12-18 Hebrew web content already exists to support it. Muse posts and Grok answer-engine checks support it; they are not separate tests.
Read: 4 weeks after the new Hebrew metadata goes live. Measure Hebrew keyword ranks and IL product page views to installs.

---

## Founder only

Order matters. Nothing here is for an agent.

1. **Vercel env check (deadline 2027-01-14).** Vercel dashboard, project `new-resume-builder-ai`, Settings, Environment Variables, Production. Confirm `OPENAI_MODEL_PLAN`, `OPENAI_MODEL_WRITER`, `OPENAI_MODEL_FAST`, `AGENT_SDK_MODEL` are either unset (code defaults are GPT-6 since #227) or set to a GPT-6 id. Any value with `gpt-4o` or `gpt-4.1` must change, then redeploy. 5 minutes.
2. **Review the 10 calibration labels** in web `evals/resume-optimizer/calibration.ts`. Waiting since 2026-11-25.
3. **Pick the traffic test.** Approve or edit the Hebrew listing drafts in iOS #258. Then 1.6.4 carries #258's review prompt and the new Hebrew metadata (App Store Connect, your step: no upload credential exists for agents).
4. **Read-only check: old 1.5.6 packs off sale.** App Store Connect, Resumely, In-App Purchases. Confirm the 1.5.6-era packs show "Removed from Sale" and only the current packs (5, 14) and Pro are for sale. Change nothing unless an old pack is still on sale; then removing it is your step. Billing itself (`EXPORT_CREDITS_ENABLED`) has been on since 2026-11-08 and needs no decision.
5. **Merge or close (my triage, your click):**

| PR | What | Call |
|---|---|---|
| iOS #259 | Build 44 two-account QA, partial | Merge as a partial record after the conflict is fixed (Codex C5) |
| iOS #258 | ASO drafts + review prompt after Preview export | Keep. Ships in 1.6.4 once you approve the listing |
| iOS #255 | Build 43 deletion QA notes | Merge (docs) |
| iOS #229 | Old progress note | Close (superseded) |
| iOS #225 | v3 screenshots + App Preview, 117 files, conflicting | Keep. Not now (see below) |
| iOS #219 | Reject a PDF without the résumé name | Keep. Codex C3 refreshes it |
| iOS #218 | Account deletion removes files (edge function) | Keep. Codex C4 refreshes it. Deploying the function is yours |
| iOS #216 | App Review submission record | Merge (docs) |
| iOS #212 | Payments Sandbox record | Merge (docs) |
| Web #220 | Supabase key runbook | Merge (docs) |
| Web #209 | Open the iOS app after password reset | Keep draft. Not now |
| Web #200-#202 | Paddle web checkout, flag off | Keep. Not now |
| Web #171 | Review screen drops "interview-ready" | Codex C2 refreshes it |
| Web #165, #166 | Hebrew bidi in free-check and dashboard | Codex C2 refreshes them |

6. **Muse approvals:** reply "Approved" or "Needs more work" per item, in Muse.
7. **Deploys, migrations, edge functions, App Store Connect, publishing:** always you, after a yes in that message.

---

## Codex

Rules for every Codex task: open a PR, do not merge. Never deploy, run migrations, deploy edge functions or change env vars. One task at a time; paste the next one only after Claude reviews the PR.

### C1. Web: fail the build if a retired OpenAI model comes back as a default (deadline guard)

```
Repo: /Users/nadavyigal/Developer/ResumeBuilder/new-ResumeBuilder-ai- (GitHub nadavyigal/new-ResumeBuilder-ai-).
Branch: create codex/retired-model-guard from origin/main.

Context: OpenAI shuts down gpt-4o, gpt-4o-mini and gpt-4.1-mini on 2027-01-14. PR #227 moved every default to GPT-6 (src/lib/model-tiers.ts lines 34-36: PLAN gpt-6.2-sol, WRITER gpt-6.1-terra, FAST gpt-6-luna). Nothing stops a future change from adding a retired id back.

Task:
1. Add one Jest test, tests/lib/no-retired-model-defaults.test.ts, that reads every .ts and .tsx file under src/ and fails if a string literal equals or starts with "gpt-4o", "gpt-4.1" or "gpt-3.5". Comments do not count: only quoted string literals. List each offending file and line in the failure message.
2. Add a test that resolveModel (or whatever src/lib/model-tiers.ts exports to pick a model) returns gpt-6.2-sol, gpt-6.1-terra and gpt-6-luna when OPENAI_MODEL_PLAN, OPENAI_MODEL_WRITER and OPENAI_MODEL_FAST are unset. Read the file first and use its real export names.
3. Do not change any model id, prompt or route. Test files only, plus one line in tasks/progress.md.
4. No new dependencies.

Verify: run scripts/check.sh (lint + typecheck + Jest). Paste its last 20 lines in the PR body.
Then: open a PR titled "test: fail on retired OpenAI model defaults", body = what the tests check and the check.sh output. Do not merge. Do not deploy.
```

### C2. Web: refresh the Hebrew bidi and copy fixes (#165, #166, #171)

```
Repo: /Users/nadavyigal/Developer/ResumeBuilder/new-ResumeBuilder-ai- (GitHub nadavyigal/new-ResumeBuilder-ai-).
Open PRs: #165 (fix/he-free-check-bidi), #166 (fix/he-dashboard-bidi), #171 (fix/review-screen-outcome-copy). All are from October and behind main.

Task, one PR at a time, in this order: #165, #166, #171.
1. Check out the PR branch. Merge origin/main into it (do not rebase, do not force-push).
2. Resolve conflicts. In tasks/progress.md and tasks/lessons.md keep both sides' entries. In src/messages/en.json and he.json keep main's keys and add the PR's keys; never drop a key.
3. Run scripts/check.sh. Fix only failures caused by the merge.
4. Push to the same branch. Comment on the PR: what conflicted, how you resolved it, the last 20 lines of check.sh.
5. Mark #171 ready only if its copy still matches main's screens; otherwise comment what changed.

Rules: no new copy beyond what the PR already had. No new dependencies. Do not merge. Do not deploy.
```

### C3. iOS: refresh #219 (reject an exported PDF without the résumé name)

```
Repo: /Users/nadavyigal/Developer/ResumeBuilder/ResumeBuilder IOS APP (GitHub nadavyigal/ResumeBuilder-IOS-APP).
PR: #219, branch feat/pdf-contains-resume-text. Files: ResumeBuilder IOS APP/Core/Export/PDFDownloadValidator.swift, ResumeBuilder IOS APP/Core/Export/ResumeExportAction.swift, ResumeBuilder IOS APPTests/PDFDownloadValidatorTests.swift.

Task:
1. Use a separate git worktree for the branch. Copy Secrets.xcconfig from the main checkout root into the worktree root (it is gitignored; never commit it).
2. Merge origin/main into the branch (no rebase, no force-push). Resolve conflicts.
3. Check the validator still accepts a Hebrew résumé whose name is in Hebrew (right-to-left text extracted from PDFKit). Add a test for that case if none exists.
4. Run scripts/check.sh (full run, iPhone 17 on iOS 26.5). If the simulator cannot run, run scripts/check.sh --fast and say so.
5. Push. Comment on #219 with what changed and the last 20 lines of check.sh. Leave it as a draft.

Rules: read tasks/lessons.md first. Use @Observable and @MainActor, never ObservableObject. No new dependencies. Do not merge. No App Store or TestFlight steps.
```

### C4. iOS repo: refresh #218 (account deletion removes uploaded files)

```
Repo: /Users/nadavyigal/Developer/ResumeBuilder/ResumeBuilder IOS APP (GitHub nadavyigal/ResumeBuilder-IOS-APP).
PR: #218, branch feat/account-deletion-removes-files. Files: supabase/functions/delete_account/{account-deletion.ts,account-deletion.test.ts,index.ts}, tasks/progress.md, tasks/todo.md.

This touches user data. Two AI reviews are required before the founder merges.

Task:
1. Merge origin/main into the branch (no rebase, no force-push). Resolve conflicts, keeping both sides' entries in tasks/*.md.
2. Run the function's tests (read the test file header for the command; Deno). Run scripts/check.sh --fast for the iOS side.
3. Confirm in the PR comment: which storage bucket and path prefix are deleted, that deletion is scoped to the deleting user's id only, and what happens when storage deletion fails (account deletion must not silently succeed with files left).
4. Push. Comment with the test output. Leave it as a draft.

Never deploy the edge function. Never run a migration. Do not merge.
```

### C5. iOS: fix the conflict in #259 (two-account QA record)

```
Repo: /Users/nadavyigal/Developer/ResumeBuilder/ResumeBuilder IOS APP (GitHub nadavyigal/ResumeBuilder-IOS-APP).
PR: #259, branch docs/iphone13-build44-qa. Docs only (3 files, +28).

Task: merge origin/main into the branch, keep both sides' entries in tasks/progress.md and any other conflicted docs, push. In the PR body, add one line at the top: "Partial record: guest and account B showed none of account A's data. Not done: populated list on A, return to A." No code changes. Do not merge.
```

---

## Grok

Rules: Grok's output is checked against the repo by Claude, not taken from chat. Grok writes to the vault only in `11-Journal`, and only through a PR. No invented numbers. Give a source URL for every fact.

### G1. Hebrew App Store keywords: what the Israeli store shows today

```
You are researching the Israeli App Store (iPhone) for a Hebrew and English résumé app called "Resume AI - CV Builder" (Resumely, App Store id 6776752349).

For each of these Hebrew search terms, list the top 10 iPhone apps the IL store shows today, in order, with app name and developer:
קורות חיים, בניית קורות חיים, כתיבת קורות חיים, קורות חיים באנגלית, מכתב מקדים, התאמת קורות חיים למשרה, קו"ח, חיפוש עבודה.

Then:
1. Mark which terms show Resume AI - CV Builder, and at what position.
2. For each term, how many of the top 10 have the term in their app name or subtitle.
3. Suggest a Hebrew subtitle (max 30 characters) and a Hebrew keyword field (max 100 characters, comma separated, no spaces after commas, no word that is already in the app name).

Rules: only what you can see or cite. If you cannot see live IL store results, say so and stop; do not guess rankings. No claims that the app beats or passes ATS. No em dashes. Give the date and source for every list.
```

### G2. Answer-engine baseline after the Hebrew content (2026-12-18)

```
Ask each of these questions in ChatGPT, Perplexity, Gemini and Grok (new chat, no login history if possible). Record, per answer: does it name "Resumely" or "Resume AI - CV Builder" (yes/no), which apps it names instead, and any URL it cites.

English:
1. best iPhone app to tailor my resume to a job posting
2. resume app that supports Hebrew right to left
3. how do I check if my resume matches a job description on my phone
Hebrew:
4. איזו אפליקציה מתאימה קורות חיים למשרה
5. אפליקציה לכתיבת קורות חיים בעברית לאייפון

Output: one table (question x engine), then 3 lines: where Resumely is missing, which cited pages show up most, and one fact those pages have that resumelybuilderai.com might not.
Rules: report only what the engines said, with the date. No invented results. No em dashes.
```

### G3. Hebrew job-seeker communities where a founder may post

```
Find up to 10 active Hebrew-language communities (Facebook groups, Telegram channels, forums, subreddits) for Israeli job seekers where a founder may post about a résumé tool. For each: name, link, approximate members (only if shown), last post date you can see, and the exact rule about self-promotion (quote it, max 15 words, or say "no rule found").
Exclude any that forbid promotion. Sort by how recently they were active.
Rules: no guesses about rules or sizes. No em dashes. Do not join, post or message anyone.
```

---

## Muse

Rules: drafts only. Never publish, schedule, edit a profile or delete anything without the founder's "Approved" on that exact item. Billing is on: iOS exports past the 3 free ones need a pack or Pro, so no draft may say or imply that exporting is free, unlimited or included. "Free to download" stays allowed (kit rule 4). Source of truth: the vault kit `02-Products/ResumeBuilder/social-muse/resumely-muse-kit-v2.md`. Hooks use curiosity or a concrete result, never shame or fear. No invented numbers or testimonials. No prices. Match Score is always "an estimate". No ATS promises. No em dashes. Claude runs `clean-copy` on every draft before the founder approves.

### M1. Instagram carousel: "Paste the job. See what's missing."

```
Use only the Resumely Marketing Context Kit (v2) I gave you. Draft, do not publish or schedule. Do not say or imply that exporting is free or unlimited.

Make one Instagram carousel, 5 slides, for content pillar 1 "Fit before you apply".
Flow: add your résumé, paste the job posting or its link, see the Resumely Match Score (an estimate) and the top gaps, fix the first gap, export a PDF.
Give me: the text on each slide (max 12 words per slide), a visual note per slide using only the app colors and screenshots listed in the kit, and a caption (max 60 words) ending with one call to action from section 4.8.
Make an English version and a Hebrew version (natural Hebrew, right to left, not a word-for-word translation).

Rules: hook is curiosity or a concrete result, never shame or fear. No numbers, reviews or testimonials that are not in the kit. No prices. Say "an estimate" with the Match Score. No ATS promises. No em dashes. Show me the finished slides and caption; I will answer "Approved" or "Needs more work".
```

### M2. Facebook post in Hebrew: pillar 6 "Hebrew and English"

```
Use only the Resumely Marketing Context Kit (v2). Draft, do not publish.
One Facebook post in Hebrew, max 80 words, for pillar 6: Hebrew résumés that render correctly right to left, alongside English. One image idea using a real app screenshot from the kit. One call to action from section 4.8.
Same rules as before: curiosity or concrete-result hook, no invented numbers, no prices, no ATS promises, no "flawless" claims about Hebrew export (the kit allows "renders correctly"), no em dashes. Show me the final post; I answer "Approved" or "Needs more work".
```

### M3. Reel script: "From phone to finished PDF" (pillar 5)

```
Use only the Resumely Marketing Context Kit (v2). Draft, do not publish.
Do not say or imply that exporting is free or unlimited.
A 20-second Instagram Reel script for pillar 5: tailor on the phone, pick a template, export a PDF, add a cover letter for the same job. Give: shot list with seconds, on-screen text per shot (max 8 words), voiceover line per shot, and the caption (max 40 words). Use only real app screens named in the kit. English first, then Hebrew.
Same rules: no invented numbers, no prices, Match Score is an estimate, no ATS promises, no em dashes. Show me the final script; I answer "Approved" or "Needs more work".
```

### M4. Profile check, report only

```
Look at the public Resumely Facebook page and Instagram profile. Report only, change nothing.
List: bio text, link in bio, contact info shown, last post date. Flag any personal phone number or personal email (kit rule 12) and any claim that breaks the kit's "Do NOT claim" list. Propose fixed text for each flag as a draft. Do not edit anything.
```

---

## Not now

| Item | Waits on |
|---|---|
| iOS #225 v3 screenshots + App Preview (117 files, conflicting) | The Hebrew listing test (G1 + #258). Redo captions from the approved listing, then refresh the PR |
| Web #200-#202 Paddle web checkout | Web demand. With 0 purchases on iOS, a second checkout adds nothing yet |
| Web #209 open the iOS app after password reset | A reset complaint or a measured reset drop-off |
| Paid ads | Off per the Muse kit; revisit after the listing test reads |
| Naming or comparing ChatGPT in content | Founder decision, marked pending in the Muse kit |
| Wave 3 agent guardrails (Stop hook, verify skill) | Due about 2026-12-27 per `tasks/progress.md` |

## Review loop

The founder pastes each agent's output (PR link, research table, or draft) back into the Resumely session. Claude checks it against the repo and these rules and answers ACCEPT, REVISE (with exact fixes) or REJECT.
