# CLAUDE.md — ResumeBuilder iOS

> Claude Code-specific instructions. AGENTS.md is the primary router — read it first.

## Session Start
1. Read `tasks/lessons.md`
2. Read `tasks/progress.md`
3. Read `tasks/todo.md` if implementing a story
4. State objective in one sentence before planning

## Planning
- Use plan mode for any task touching >2 files
- Read only the workflow file relevant to your task (see AGENTS.md routing table)
- Write the plan to `tasks/todo.md` before writing code
- Follow `.agent-os/workflows/feature-planning.md` for new features

## Implementation
- One story at a time — implement, verify, report, then ask before the next
- Follow `.agent-os/workflows/story-implementation.md`
- All new screens go in `Features/V2/` — not the older `Features/` folder
- Use `@Observable` + `@MainActor` — not `ObservableObject`/`@Published`
- Use `Endpoint` enum via `APIClient` — never hardcode URLs
- No new dependencies without asking
- No unrelated file changes (scope gate: >3 unexpected files → stop and surface)

## After Implementation
- Xcode build check required before "done"
- Run relevant tests in `ResumeBuilder IOS APPTests/`
- Simulator smoke test for any UI change
- Mark `tasks/todo.md` items done
- Update `tasks/progress.md`
- Add lesson to `tasks/lessons.md` if a mistake was caught

## Session End
- Update `tasks/session-log.md` with: files changed, decisions made, next action
- Ensure `tasks/progress.md` reflects current state

## Memory
- `tasks/lessons.md` — corrections, bad patterns, failed approaches (add immediately)
- `tasks/todo.md` — current story plan and checklist
- `tasks/progress.md` — project-level dashboard
- `tasks/session-log.md` — end-of-session summary

## Second Brain (Builder OS vault)

Vault: `/Users/nadavyigal/Developer/Nadav Builder OS`. Product context, past decisions and lessons live there, not in this repo. Added 2026-12-09: in the 60 days before, no session opened it.

- **Before planning** a feature, release, pricing or strategy change: read `02-Products/ResumeBuilder/ResumeBuilder Brain Map.md` (short, regenerated daily), then `grep -ril "<topic>"` the vault and open only the matching notes. Do not read `wiki-index.md` whole (about 14k tokens).
- **After** a release, a durable decision or a lesson: add one dated line to `02-Products/ResumeBuilder/ResumeBuilder.md` under Current State, and one new file in the vault's `log/` (`YYYY-MM-DD-short-title.md`; never edit `wiki-log.md`, it is built from them). The vault is backed up nightly; do not commit it from this repo.
- Skip the vault for small fixes, copy edits and test-only work.

## Session End Rule: Nothing Stays Local

Every session that produces committed code ends with a push and an open PR (or an explicit handoff) before declaring done. No exceptions. This applies to Claude Code, Codex, and Cursor alike.

1. Before declaring done, run `git status --short --branch` and `git log --oneline @{u}..` and report the output in the final message.
2. If you cannot push or open a PR, end with exactly: "N commits are local-only on branch X - you need to push and open a PR."
3. Never leave work in a worktree without reporting the worktree path and branch in the final message.
4. Safety net: the Agentic OS Stranded Work board (`./agentic-os refresh`, then PROJECT-STATUS.md) lists every unpushed branch, local-only commit, and leftover worktree across all projects. It runs as part of the morning brief.
