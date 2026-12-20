# Review rules (Resumely iOS)

How many AI reviews a PR needs: Agentic OS `GLOBAL-WORKFLOWS.md` section 7b.
This file says what a review must look for.

## Blockers (must be fixed before merge)

- A bug or a regression in behavior that worked before.
- A security hole: a secret in source, a hardcoded API URL, a token in logs.
- Anything that can lose, leak or mix up user data (resumes, scores, credits).
- A build that fails, or `scripts/check.sh` not run or not passing.
- Scope creep: changes the PR description does not explain.

Resumely iOS-specific blockers:

- Account isolation: state, caches or StoreKit locks from one account that can
  show up after sign-out and sign-in as another account.
- StoreKit / export credits: a purchase that can be lost, granted twice, or
  credited to the wrong user.
- Swift 6 concurrency: a new type that is not `Sendable` or `@MainActor`, or a
  sync `@MainActor` XCTest touching an `@Observable` (must be `async`).

## Evidence

Every finding names `Path/File.swift:line` and what goes wrong, with an input
or step that shows it. No file:line evidence, no blocker.

## Nits
At most five nits per review, clearly marked as nits. They never block a merge.
