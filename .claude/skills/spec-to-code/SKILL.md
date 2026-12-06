---
name: spec-to-code
description: "Take a requirements doc (docs/NNN.md) from spec to working code: clarify and build the Quint model, write the traces, update the code and the replay driver, and finish with every check green. One human stop, for the clarifying questions."
disable-model-invocation: true
argument-hint: docs/NNN.md
---

# Spec to code

Input: a requirements doc, e.g. `docs/002.md` (the argument; if none, take the doc that has no
spec in `quint/` yet, and say which). Output: the doc's behaviour modelled in Quint, the code
implementing it, and the commit check green, with the replay proving that code and model agree.

The spec is the ground truth. The code follows the spec, never the other way round.

## Rules

- The project already has the Quint checks that the quint-checks skill sets up: `quint/check.sh`,
  `quint/generate-traces.sh`, a replay core, one replay suite per spec, and the build tasks
  `quintCheck`, `quintTraces`, `quintTraceTest` and `quintLiveTest`. The build tool can spell
  these names in its own style, such as `just quint-check`. Find them in the build configuration.
- Check the tools first: `quint`, `jq`, and the build tool and toolchain of the project. Use the
  project's doctor task if it has one. Run the tools through the build tasks, which find them;
  leave PATH as it is.
- Run every check through the build tasks: `quintCheck`, `quintTraces`, `quintTraceTest`, the
  commit check, and the mutation task if the project has one. Check with `quint run`, never
  `quint verify`.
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
3. Show the type sketch (types, `var`s, actions, invariants, observations) and what the code will
   look like (entry points, components, state). Get approval once. Everything after this runs
   without stopping, except where "When to stop" says so.

### 2. Model

Follow the quint-modeling spine and the conventions of the existing specs in `quint/`:
- `quint/<name>.qnt`: header comment, `const`s, `var`s, `lastCall` and `params` (every action
  keeps `params`), guarded actions, `step` as `any { ... }` so `mbt::actionTaken` names the leaf
  action, `invariant`s, `observation`s, an instance module with small constants.
- `quint/<name>_test.qnt`: scenario tests. Use `.expect(...)` for assertions, not an `all { }`
  step (it would add a state the replay treats as a call). `.fail()` tests a disabled action.
  Instantiate the spec with the same constants as the instance module.
- Add the instance to `INSTANCES` in `quint/check.sh`, and `generate` / `scenarios` lines to
  `quint/generate-traces.sh` (choose trace and step counts that reach every observation).
- Every disabled behaviour that the code must still reject goes in a `params` set that the
  driver replays (see `checkRejected` in an existing driver).
- `quintCheck` until green: typecheck, scenario tests, no violation, every observation above 0%,
  no deadlock. Then one spec mutation must fail it; revert it.

### 3. Traces

`quintTraces`. Every observation must be reached in the written traces (the script fails
otherwise). Commit-ready files land in the trace folder of the replay suites (the `OUT` default
of `quint/generate-traces.sh`).

### 4. Code

- Implement the doc in the production code, following the layout of the existing features. Add
  ordinary unit tests that follow the doc's examples.
- Write a replay suite for the spec, copying an existing suite and naming it the same way, so
  that `quintTraceTest` finds it: an action type per spec action, `init`, `step`, `expected`,
  `specState`/`codeState`, `checkRejected`, `checkQueries`, spelled as the existing suites spell
  them. If the existing suites are registered in the build configuration, register the new one
  the same way. Keep the replay core as it is unless the new spec needs something the core lacks;
  if it does, extend the core generically and keep the existing drivers passing.
- Read private state the way the existing drivers do: the public API, a test in the same module,
  or reflection. Change production code only to implement the doc, never to make it testable.
- The commit check until green.

### 5. Prove the checks bite

Run at least three mutations per new behaviour (wrong value, wrong branch or boundary, extra
behaviour on a rejected input). Use the project's mutation task if it has one, and read its usage
first; otherwise put each fault in the code by hand, run the unit tests and the replay suite, and
revert the fault. When the task replaces text, the old text must occur exactly once in the file
(watch doc comments). The replay must catch each mutation. A surviving mutation means the spec,
the driver or the traces are too weak: strengthen them, then re-run.

Then run `quintLiveTest` with `QUINT_SEED` set to three different seeds.

### 6. Document and report

Update `quint/README.md` (spec table row, replay notes, what is not covered, assumptions), and
the root `README.md` if it lists the API. Report:
- the assumptions you asked about and the answers,
- per spec: invariants and each observation's % in simulation and in the replay traces,
- the mutation table (mutation, unit, replay) and the live seeds with results,
- the commit check result,
- what is not covered, and the recommended next doc.

## When to stop and ask

Stop only for these, with the evidence:
- The project has no Quint checks (no `quint/check.sh` or no replay core). Stop before stage 1,
  and recommend `/quint-checks` to set them up.
- A replay fails and the doc does not say whether the spec or the code is right. Read the doc
  first; if it decides, fix the side that disagrees with it. Never edit the spec to match broken
  code.
- The doc contradicts itself or an earlier doc.
- A check cannot be made to pass after two honest attempts at the same failure.
- A tool is missing and the doctor task, if any, cannot fix it (say what to install).
