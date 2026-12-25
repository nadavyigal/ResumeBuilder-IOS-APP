# AGENTS.md — ResumeBuilder iOS

**Run `scripts/check.sh` before saying done** (`--fast` builds without the simulator run). Review rules: `REVIEW.md`.

> Thin router. Read this first, then load only what you need.
> Do not load every Agent OS file — use the routing table below.

## Always Start With
1. Read `tasks/lessons.md` — known bugs, rules, past corrections
2. Read `tasks/progress.md` — current state, active story, blockers
3. State the objective in one sentence before planning or coding

## Workflow Routing

| Task type | Files to read |
|-----------|--------------|
| Planning a feature | `tasks/lessons.md` → `tasks/progress.md` → `.agent-os/workflows/feature-planning.md` → `docs/product/current-product-state.md` → `docs/architecture/current-ios-architecture.md` → relevant template |
| Implementing a story | `tasks/lessons.md` → `tasks/todo.md` → `.agent-os/workflows/story-implementation.md` → approved spec in `docs/specs/` |
| Fixing a bug | `tasks/lessons.md` → `.agent-os/workflows/bug-fix.md` → relevant error/log/file |
| iOS QA review | `tasks/lessons.md` → `.agent-os/workflows/ios-qa-review.md` → `docs/qa/ios-qa-checklist.md` |
| Resume output review | `.agent-os/workflows/resume-output-review.md` → `docs/qa/resume-output-quality-checklist.md` |
| TestFlight readiness | `.agent-os/workflows/testflight-review.md` → `docs/qa/testflight-checklist.md` |
| PR summary | `.agent-os/workflows/pr-review.md` → `.agent-os/templates/pr-summary-template.md` |
| Progress update | `.agent-os/workflows/progress-update.md` |
| Self-improvement | `.agent-os/workflows/self-improvement.md` |

## Before you change something a user can see
- Read `PRODUCT.md` (who it is for, what it may promise) and `DESIGN.md` (colors, type, components).
- Data, sign-in, payments, uploads or AI input: read `docs/security-principles.md`.
- Before you commit a change a user can see or feel, run the `verify` skill (`.agents/skills/verify/SKILL.md`): it runs the app and tries to break the change.

## Verification Before Done
- When reconciling shipped-build truth, run `scripts/validate-store-version.sh` and `python3 -m unittest discover -s scripts -p 'test_measurement_contract.py'`; a planned future release may intentionally differ from the store and must be labelled as such.
- Xcode build must succeed (no errors)
- Relevant tests must pass
- Simulator smoke test for any UI change
- Update `tasks/todo.md` and `tasks/progress.md`

## Self-Learning Rule
After any mistake, correction, failed build, or bad pattern: add a lesson to `tasks/lessons.md` immediately using the lesson template.

## Progress Update Rule
After any meaningful task or story completion: update `tasks/progress.md`.

## Critical iOS Rules (always apply)
- Extend `Features/V2/` — not the older `Features/` folder
- Use `@Observable` + `@MainActor`, not `ObservableObject`/`@Published`
- Swift 6 strict concurrency is on — every new type must be `Sendable` or `@MainActor`
- Never hardcode API URLs — use the `Endpoint` enum via `APIClient`
- No new SPM packages without asking
- Dark mode only — do not change `.preferredColorScheme(.dark)`
- API_BASE_URL comes from Info.plist, not from source code

## Example Prompts
- "Plan the resume section editing feature" → feature-planning workflow
- "Implement story: add PDF share button" → story-implementation workflow
- "Fix crash in TailorView on upload" → bug-fix workflow
- "Run iOS QA for Score tab" → ios-qa-review workflow
- "Review resume output quality" → resume-output-review workflow
- "Is the app TestFlight-ready?" → testflight-review workflow
- "Write a PR summary" → pr-review workflow
- "Update project progress" → progress-update workflow

## Session End Rule: Nothing Stays Local

Every session that produces committed code ends with a push and an open PR (or an explicit handoff) before declaring done. No exceptions. This applies to Claude Code, Codex, and Cursor alike.

1. Before declaring done, run `git status --short --branch` and `git log --oneline @{u}..` and report the output in the final message.
2. If you cannot push or open a PR, end with exactly: "N commits are local-only on branch X - you need to push and open a PR."
3. Never leave work in a worktree without reporting the worktree path and branch in the final message.
4. Safety net: the Agentic OS Stranded Work board (`./agentic-os refresh`, then PROJECT-STATUS.md) lists every unpushed branch, local-only commit, and leftover worktree across all projects. It runs as part of the morning brief.
