---
name: spec-to-code
description: Take a requirements doc (docs/NNN.md) from spec to working Rust: clarify and build the Quint model, write the traces, update the Rust code and the replay driver, and finish with every check green. One human stop, for the clarifying questions.
disable-model-invocation: true
argument-hint: docs/NNN.md
---

# Spec to code

Input: a requirements doc, e.g. `docs/002.md` (the argument; if none, take the doc that has no
spec in `quint/` yet, and say which). Output: the doc's behaviour modelled in Quint, the Rust
implementing it, and `just check` green, with the replay proving that code and model agree.

The spec is the ground truth. The Rust follows the spec, never the other way round.

## Rules

- `just doctor` first. It checks `cargo`, `quint`, `jq` and `just`. `just` finds `cargo` and
  `quint` itself (rustup toolchain, `tools/bin/quint` npx shim), so never edit PATH by hand.
- Run every check through `just`: `quint-check`, `quint-traces`, `quint-trace-test`, `check`,
  `mutate`. Check with `quint run`, never `quint verify`.
- Existing docs' specs, traces and tests must keep passing. A changed committed trace is fine
  only when this doc's spec change caused it.
- Use `command cp -f` (not `cp`) and `sed -i ''` (BSD) when scripting file operations.
- Leave the commit to the user.

## Stages

### 1. Clarify (the one human stop)

1. Read the doc. Use the quint:quint-modeling skill's from-requirements intake to extract entities,
   operations, properties, and the assumptions the doc leaves implicit.
2. Ask the user, in one `AskUserQuestion` call, every question the doc leaves open that changes
   the model: scope, granularity, silent behaviour (other methods, errors, bad input, limits),
   and state shape. Record each answer as an assumption in the spec header and `quint/README.md`.
3. Show the type sketch (types, `var`s, actions, invariants, observations) and what the Rust will
   look like (route, handler, state). Get approval once. Everything after this runs without
   stopping, except where "When to stop" says so.

### 2. Model

Follow the quint-modeling spine and the conventions already used in `quint/health.qnt`:
- `quint/<name>.qnt`: header comment, `const`s, `var`s, `lastCall` and `params` (every action
  keeps `params`), guarded actions, `step` as `any { ... }` so `mbt::actionTaken` names the leaf
  action, `invariant`s, `observation`s, an instance module with small constants.
- `quint/<name>_test.qnt`: scenario tests. Use `.expect(...)` for assertions, not an `all { }`
  step (it would add a state the replay treats as a call). `.fail()` tests a disabled action.
  Instantiate the spec with the same constants as the instance module.
- Add the instance to `INSTANCES` in `quint/check.sh`, and `generate` / `scenarios` lines to
  `quint/generate-traces.sh` (choose trace and step counts that reach every observation).
- Every disabled behaviour that the Rust must still reject goes in a `params` set that the
  driver replays (see `OUT_OF_SCOPE` and `check_rejected` in `tests/replay_health.rs`).
- `just quint-check` until green: typecheck, scenario tests, no violation, every observation
  above 0%, no deadlock. Then one spec mutation must fail it; revert it.

### 3. Traces

`just quint-traces`. Every observation must be reached in the written traces (the script fails
otherwise). Commit-ready files land in `tests/quint-traces/`.

### 4. Rust

- Implement the doc in `src/` (`src/lib.rs` for the router and handlers, `src/main.rs` stays thin).
  Add ordinary unit tests that follow the doc's examples.
- Write `tests/replay_<name>.rs`, copying `tests/replay_health.rs`: an action type per spec action,
  `init`, `step`, `expected`, `spec_state`/`code_state`, `check_rejected`, `check_queries`. Add the
  `[[test]] name = "replay_<name>" harness = false` entry to `Cargo.toml`. Do not change
  `tests/common/mod.rs` unless the new spec needs something the core lacks; if it does, extend the
  core generically and keep the existing driver passing.
- Read private state by reflection-free means only (public API, or a test in the same crate). Do
  not change production code to make it testable.
- `just check` until green.

### 5. Prove the checks bite

Run at least three mutations per new behaviour with `just mutate NAME FILE OLD NEW` (wrong value,
wrong route/boundary, extra behaviour on a rejected input). `OLD` must occur exactly once in the
file (watch doc comments). Each must exit 0 (the replay catches it). A surviving mutation means the
spec, the driver or the traces are too weak: strengthen them, then re-run.

Then run `QUINT_SEED=<n> just quint-live-test` with three different seeds.

### 6. Document and report

Update `quint/README.md` (spec table row, replay notes, what is not covered, assumptions), and
the root `README.md` if it lists the API. Report:
- the assumptions you asked about and the answers,
- per spec: invariants and each observation's % in simulation and in the replay traces,
- the mutation table (mutation, unit, replay) and the live seeds with results,
- the `just check` result,
- what is not covered, and the recommended next doc.

## When to stop and ask

Stop only for these, with the evidence:
- A replay fails and the doc does not say whether the spec or the code is right. Read the doc
  first; if it decides, fix the side that disagrees with it. Never edit the spec to match broken
  code.
- The doc contradicts itself or an earlier doc.
- A check cannot be made to pass after two honest attempts at the same failure.
- A tool is missing and `just doctor` cannot fix it (say what to install).
