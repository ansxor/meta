---
name: verification
description: >
  Two-stage verification and bug-fixing workflow: (1) property-based and
  model-based testing with tear to clear out implementation bugs and pin
  regressions; (2) ephemeral TLA+ model checking with everystate—committed to
  git history, then removed to avoid polluting future context—to catch subtle
  design, concurrency, ordering, and state-machine bugs.
---

# Verification

Verify a target in two stages, fixing real bugs surfaced by each stage: run
`tear` first to clear out implementation and edge-case bugs quickly, then model
the remaining concurrency/protocol/state-machine risks with `everystate`. Read
each tool's upstream skill before running that stage—this skill only defines
the combined workflow and where it diverges from upstream defaults.

## Stage 1: Property & Model-Based Testing (`tear`)

1. Read and follow the upstream skill: run `tear skill` if installed, or fetch
   `https://raw.githubusercontent.com/anomalyco/tear/dev/skills/tear/SKILL.md`.
2. Pick the lightest layer that reaches the risk (PBT for stateless rules,
   `tear test` MBT with `concurrency: 2` for stateful/async/concurrent code,
   system/specialized hosts for multi-process or external boundaries). Work in
   small passes and prove each harness can fail with a planted bug.
3. **Fix real bugs** (overriding upstream's report-only default): replay the
   shrunk token (`--twice` on MBT to verify determinism), fix the root cause,
   re-run the token plus a fresh search, and record the minimized regression.
4. **Keeping vs. cleaning up `tear` tests:**
   - **The user's own repo (e.g. `ansxor/*`) or a repo already using `tear`:**
     pin regressions (`.example(...)` or `tear pin` / `tear export`) and keep
     the `tear` tests wired into the project's test commands (with
     `.tear-failures/` in `.gitignore`).
   - **Someone else's repo without `tear`:** translate each confirmed failure
     into a standalone deterministic regression test in the repo's existing
     test runner, then remove the temporary `tear` tests, `.tear-failures/`,
     and `tear` dependency (after Stage 2 finishes, if running both stages) so
     no unwanted tooling leaks upstream.

## Stage 2: Ephemeral Model Checking (`everystate`)

Skip only for purely stateless/algorithmic targets with no ordering,
concurrency, retry, timeout, or guarded-lifecycle risks.

1. Fetch and follow the upstream skill:
   `https://raw.githubusercontent.com/mattzcarey/everystate/main/skills/formal-verification/SKILL.md`
2. Put TLA+ specs and `.cfg` files in a dedicated ephemeral directory
   (e.g. `verification/`).
3. Model the promises, prove the spec can fail (mutation check), and use
   `everystate conform` where closing the model-vs-code gap helps.
4. **Fix real bugs** (overriding upstream's report-only default). On every
   violation, check the code first—fix real bugs in code, fix modeling mistakes
   in the spec, never weaken a property to get a pass. Re-run the Stage 1
   `tear` tests after any code fix; if the fix changes the architecture or adds
   new state/transitions, extend the `tear` tests to cover them too.
5. **Ephemeral artifact git choreography** (once the spec passes against the
   fixed code):
   - Commit the code fixes cleanly (remove any temporary `observe` trace hooks
     first).
   - Commit the passing models (`verification/`), recording in the commit
     message: the command run, state counts, bounds, properties checked,
     assumptions/omissions, and which files/functions the actions model.
   - Immediately commit removing `verification/` (`git rm -r verification/`) so
     git history keeps the artifact without polluting future context.

## Reporting

Never weaken checks to pass. Report what was checked, bounds/run counts,
assumptions, bugs fixed, and what remains outside the models or harnesses.
