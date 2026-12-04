---
name: quint-checks
description: Build Quint specs of the stateful components in a repository, check them by simulation, and replay Quint traces on the real code (model-based testing) from the commit check.
disable-model-invocation: true
---

# Quint specs with trace replay

Build an executable Quint spec for each stateful component in the repository. Then replay random runs of the specs on the real code, so that the build fails when the code and its spec disagree.

If the user gave a scope with the command, such as a folder or a list of components, limit the work to that scope. Otherwise, cover the whole repository. If the user asked for specs only, skip phases 4 and 5.

## Rules

- Use the quint:quint-modeling skill to build each spec, and the quint:quint-lang skill for syntax and the command-line tool.
- Check with `quint run`. Exhaustive model checking (`quint verify`) is outside this work.
- Keep the production code as it is. The only change to it is a mutation (a fault put in on purpose to test a check), and you revert each mutation at once.
- Leave the commit to the user.
- Stop once, after phase 1, for approval. After that, do the other phases without a stop, unless something blocks you.

## Default decisions

- **Concurrency.** Split each method into its statements, with one action for each statement, so that the steps of threads interleave. Model the lock as a variable. Add a `const USE_LOCK: bool`, and make one instance with the lock and one without it. The instance without the lock must give a counterexample.
- **Recursive types.** Quint has no recursive types and no recursion, so use value semantics. A linked list is a Quint `List`. A tree is a map from a path (`List[Dir]`, with `type Dir = L | R`) to a node. A recursive method is a bounded `fold`.
- **Failed calls.** When an operation fails without a change of state, such as a pop from an empty stack, its action is disabled in that state. A scenario test checks that the action is disabled.
- **Numbers.** All values are `int`. A float constant is a fraction of two `int` constants.

## Phase 1: plan

1. List each stateful component: a data structure, a state machine, a protocol, or a class with a lock. For each one, give:
   - the source file,
   - the fields that hold its state,
   - its operations,
   - the abstract model to compare it with: a list, a map, a set, or the history of calls.
2. List the code that you leave out, and the reason. Code that has no state to model stays out.
3. Apply the default decisions. Where one does not fit the code, give the reason and an alternative.
4. Name the build tool and the commit check. If the repository has no commit check, ask where the Quint checks go.
5. If phase 4 is in scope:
   - Recommend the components to replay: at least the simplest one, and the one with the most complex internal state.
   - Say how a test can read the private state of an object without a change to the production code: by reflection, or from a test in the same module.

Phase 1 is done when the user approves the plan.

## Phase 2: a spec for each component

Write `quint/<Component>.qnt` and `quint/<Component>_test.qnt`. Each spec has these parts:

- A header comment that names the source file, says what the spec models, and says what it leaves out.
- `const` values for sizes and value sets. An instance module gives them small values, for example `module QueueCap3 { import Queue(CAP = 3, VALUES = Set(1, 2, 3)).* }`.
- State variables that mirror the fields of the code, and state variables for the abstract model.
- For each operation, a `pure def` guard (`canX`) and a `pure def` update (`applyX`).
- For each operation, an action that changes the code state and the abstract model together. The `step` action picks an operation and its arguments with `nondet`.
- `invariant` definitions of two kinds:
  - Representation invariants: the fields agree with each other.
  - Refinement invariants: the code state, read through an abstraction function, equals the abstract model. Each return value equals the value that the abstract model gives.
- `observation` definitions: one for each action, and one for each edge state, such as full, empty, wrap-around, resize and collision.
- Scenario tests (`run` definitions) that follow the existing unit tests of the component.

`quint run` checks every `invariant` definition of the main module after every step, and counts the runs that reach each `observation` definition. An instance module that imports the spec with `.*` gets both. Declare an observation that only one instance can reach, such as an overflow that needs a small bound, in the module of that instance.

After each change, run `quint typecheck`, then `quint run`.

These Quint limits cost time:

- A built-in name, such as `size`, `length`, `append`, `put`, `tail` or `item`, cannot be a definition name (error QNT101). Add a prefix.
- Recursion gives error QNT099. Use `fold` or `foldl`.
- An action and a `pure def` need different names.
- Every action sets every variable. Write `x' = x` for a variable that keeps its value.
- In a `run` test, `.expect(...)` comes before `.fail()`.

A spec is done when:

- it typechecks, and its scenario tests pass,
- `quint run` finds no violation of an invariant,
- every observation is reached in more than 0% of the runs (0% shows an action that never fires),
- a mutation in the spec makes an invariant fail, and the mutation is reverted.

## Phase 3: a check script

Write `quint/check.sh`. Start it with `set -euo pipefail`, and make it `cd` to its own folder. It does these steps:

1. Typecheck every spec and every test file.
2. Run `quint test` on every test file.
3. Run `quint run` on each instance, with no invariant flag, so that it checks the `invariant` definitions. Fail if the output has no `Checked invariants:` line, if it counts no observation, or if a line `<name> was observed in 0 trace(s) ...` shows an observation that no run reached. `quint run` exits with 0 for an unreached observation, so read the counts.
4. Run each instance without the lock with `--invariants` and the invariants that it must break. Fail if it finds no violation.

The script lists only the instances, and the invariants that each counterexample instance must break. The specs declare the rest.

The environment variables `STEPS` (default 30) and `SAMPLES` (default 10000) set the length and the number of runs.

Phase 3 is done when the script exits with 0, and a mutation in a spec makes it exit with an error.

## Phase 4: trace replay

Read REPLAY.md and do its steps.

Phase 4 is done when every replay suite passes on the real code, and a mutation in each replayed component makes its replay suite fail.

## Phase 5: build integration

Add these tasks or targets to the build tool. Make sure that the build tool does not cache them, because they run scripts that it cannot see into.

- `quintCheck` runs `quint/check.sh`.
- `quintTraces` runs `quint/generate-traces.sh`.
- `quintTraceTest` runs `quintTraces`, then only the replay suites.

Add `quintCheck` and `quintTraceTest` to the commit check. Add them to continuous integration (CI) only if CI has `quint` and `jq`. Without them, CI replays the committed traces in its normal test run.

Phase 5 is done when the commit check passes, and its output shows that the Quint tasks ran.

## Phase 6: documentation

Write `quint/README.md` with these sections:

- How to run the checks, and the tools that they need: Quint 0.35 or later, and `jq` for the traces.
- How the replay works, with a Mermaid diagram.
- A table with these columns: spec, source file, abstract model, main invariants.
- What the specs do not cover, for example exceptions, hash functions, the memory model and performance.
- The update procedure:
  1. Change the spec before you change the code.
  2. Run `quint/check.sh`.
  3. Change the code, and run the commit check. It writes the traces again.
  4. Commit the spec, the traces and the code together.
  5. When a spec seems wrong, find out why before you change it. A spec changes to agree with the intended behaviour, not with the current code.

## Final report

Give the user:

- a table of the specs, with their invariants and the percentage of runs that reached each observation,
- the table of mutations from phase 4,
- the result of the commit check,
- what the specs do not cover, and what you recommend next.

## Worked example

If `~/dev/personal/ds/quint` exists, it holds a complete Scala example of every phase. Read the matching file when the shape of an output is unclear.

| Output | File in `~/dev/personal/ds` |
| --- | --- |
| A spec with refinement invariants | `quint/Queue.qnt` |
| Split steps, a lock and `USE_LOCK` | `quint/ThreadSafeCircularBuffer.qnt` |
| A tree as a map from paths | `quint/Tree.qnt`, `quint/BST.qnt` |
| The check script | `quint/check.sh` |
| The trace script | `quint/generate-traces.sh` |
| An ITF decoder | `src/test/scala/Itf.scala` |
| Replay suites | `src/test/scala/QueueTraceSuite.scala`, `src/test/scala/HashMapTraceSuite.scala` |
| Build tasks | `build.sbt` |
| The README | `quint/README.md` |
