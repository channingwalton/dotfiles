---
name: quint-checks
description: Build Quint specs of the stateful components in a repository, check them by simulation, and replay Quint traces on the real code (model-based testing) from the commit check.
disable-model-invocation: true
---

# Quint specs with trace replay

Build an executable Quint spec for each stateful component in the repository. Then replay random runs of the specs on the real code, so that the build fails when the code and its spec disagree.

If the user gave a scope with the command, such as a folder or a list of components, limit the work to that scope. Otherwise, cover the whole repository. If the user asked for specs only, skip phases 4 and 5. If the user asked only to examine the existing checks, do phase 1, report the gaps, and stop.

The repository can already have Quint checks. Then the work extends them: each phase adds to the files that exist, and the existing checks must still pass with the same traces.

## Rules

- Use the quint:quint-modeling skill to build each spec, and the quint:quint-lang skill for syntax and the command-line tool.
- Check with `quint run`. Exhaustive model checking (`quint verify`) is outside this work.
- Keep the production code as it is. The only change to it is a mutation (a fault put in on purpose to test a check), and you revert each mutation at once.
- Leave the commit to the user.
- Stop once, after phase 1, for approval. After that, do the other phases without a stop, unless something blocks you.

## Default decisions

- **Concurrency.** Split each method into its statements, with one action for each statement, so that the steps of threads interleave. Model the lock as a variable. Add a `const USE_LOCK: bool`, and make one instance with the lock and one without it. The instance without the lock must give a counterexample. For the trace replay, make a third instance with the lock and one thread.
- **Recursive types.** Quint has no recursive types and no recursion, so use value semantics. A linked list is a Quint `List`. A tree is a map from a path (`List[Dir]`, with `type Dir = L | R`) to a node. A recursive method is a bounded `fold`.
- **Immutable components.** Value semantics cannot show a shared array or node. Keep every version that a client holds in a list, and let `step` pick the version for each operation with `nondet`. The replay then checks that each operation leaves the old versions unchanged.
- **Loops and queries.** Model each method from its code, the queries too. A loop is a bounded `fold` that repeats the loop body. A query that uses a Quint built-in in place of the loop of the code checks the built-in, not the code.
- **Failed calls.** When an operation fails without a change of state, such as a pop from an empty stack, its action is disabled in that state. A scenario test checks that the action is disabled, and the replay checks that the real call fails.
- **Numbers.** All values are `int`. A float constant is a fraction of two `int` constants.

## Phase 1: plan

1. List the Quint work that exists: the specs in `quint/`, the two scripts, the replay core or the ITF decoder, the replay suites, the build tasks and the CI steps. Compare each part with this skill: each script with its template, each spec with phase 2, and the replay core and each replay suite with REPLAY.md. List each gap, and propose a fix for it.
2. List each stateful component that has no spec: a data structure, a state machine, a protocol, or a class with a lock. For each one, give:
   - the source file,
   - the fields that hold its state,
   - its operations,
   - the abstract model to compare it with: a list, a map, a set, or the history of calls.
3. List the code that you leave out, and the reason. Code that has no state to model stays out.
4. Apply the default decisions. Where one does not fit the code, give the reason and an alternative.
5. Name the build tool and the commit check. If the repository has no commit check, ask where the Quint checks go.
6. If phase 4 is in scope:
   - Replay every component. Leave one out only for a reason that you state, such as a state that a test cannot read.
   - Say how a test can read the private state of an object without a change to the production code: by reflection, or from a test in the same module.
   - List the test modules whose scenario tests to replay, and ask the user to choose. Each one needs a `lastCall` variable in its spec, because `quint test` records no actions.

Phase 1 is done when the user approves the plan, with the fixes to the existing work that the user accepts.

## Phase 2: a spec for each component

Read PATTERNS.md, next to this file, before you write the first spec. It shows the shape of a spec and of each default decision in Quint. When specs exist, follow their conventions too, such as the names of the instances and the shape of `params`.

Write `quint/<Component>.qnt` and `quint/<Component>_test.qnt`. Each spec has these parts:

- A header comment that names the source file, says what the spec models, and says what it leaves out.
- `const` values for sizes and value sets. An instance module gives them small values, for example `module QueueCap3 { import Queue(CAP = 3, VALUES = Set(1, 2, 3)).* }`.
- State variables that mirror the fields of the code, and state variables for the abstract model.
- If phase 4 is in scope, a `params` state variable that holds each constant that the replay needs, such as a value set to query. `init` sets it from the constants, and every action keeps it (`params' = params`). A trace holds the state variables but not the constants, so the replay reads the constants from `params`.
- If the replay reads the scenario traces of the spec, a `lastCall` variable that every action sets, as [The last call](PATTERNS.md#the-last-call) shows.
- For each operation, a `pure def` guard (`canX`) and a `pure def` update (`applyX`). For each query, a `pure def` that follows the code of the query.
- For each operation, an action that changes the code state and the abstract model together. The `step` action picks an operation and its arguments with `nondet`.
- `invariant` definitions of two kinds:
  - Representation invariants: the fields agree with each other.
  - Refinement invariants: the code state, read through an abstraction function, equals the abstract model. Each return value equals the value that the abstract model gives.
- `observation` definitions for the branches and the edge states:
  - one for each branch of each operation: each `if` branch, each `match` case, and each loop that runs no times or several times,
  - one for each edge state of each field: for example full, empty, the wrap of each index (each one separately), collision, and each resize up to the largest one that the instance can reach.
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

If `quint/check.sh` exists, keep its entries, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/check.sh` from this skill to `quint/check.sh`. Add the new specs to its two lists:

- `INSTANCES`: each instance to simulate. Every spec file needs at least one.
- `COUNTEREXAMPLES`: each instance without the lock, and the invariants that it must break.

The comment at the top of the script says what it checks. The specs declare the invariants and the observations, so the script needs no other list.

Phase 3 is done when the script exits with 0 for the existing specs and the new specs, and each of these faults makes it exit with an error: a mutation in a spec, and a wrong invariant name in `COUNTEREXAMPLES`.

## Phase 4: trace replay

Read REPLAY.md and do its steps.

Phase 4 is done when every replay suite passes on the random traces and the scenario traces, three live runs pass, the traces reach every observation, and a mutation in each replayed component makes its replay suite fail. When checks existed before this work, their traces must not change: the seed is fixed, so a changed trace shows an unintended change to an existing spec. A new `lastCall` variable is the one permitted change: without that variable, each trace must equal its old version.

## Phase 5: build integration

If the build tool already has these tasks, keep them, and check that the replay-suite filter of `quintTraceTest` selects the new suites. Otherwise, add these tasks or targets to the build tool. Make sure that the build tool does not cache them, because they run scripts that it cannot see into. In sbt 2, put the body of each task in `Def.uncached { ... }`.

- `quintCheck` runs `quint/check.sh`.
- `quintTraces` runs `quint/generate-traces.sh`.
- `quintTraceTest` runs `quintTraces`, then only the replay suites.
- `quintLiveTest` takes the seed from `QUINT_SEED`, or picks a random seed, and prints it. It runs `quint/generate-traces.sh` with `SEED` set to the seed and `OUT` set to a new temporary folder, then runs only the replay suites with `QUINT_TRACES` set to that folder. When it fails, it prints the seed again, with the command that repeats the run.

Add `quintCheck` and `quintTraceTest` to the commit check. Run `quintLiveTest` on demand, outside the commit check, because its traces change on each run.

If CI already has the Quint steps, keep them. Otherwise, in continuous integration (CI), install Quint (`npm install -g @informalsystems/quint`) and `jq`, and add these steps before the normal tests:

1. Run `quintCheck`.
2. Run `quintTraces`.
3. Run `git diff --exit-code` on the trace folder. A difference shows committed traces that do not agree with the specs.

If CI cannot install Quint, CI replays the committed traces in its normal test run. Then write in the README that CI does not check that the traces agree with the specs.

Phase 5 is done when the commit check passes, its output shows that the Quint tasks ran, and the CI configuration has the steps above or the README has the note.

## Phase 6: documentation

If `quint/README.md` exists, keep its content, and add the new specs to each section: a row in the table, the new cases in the diagram, and what the new specs do not cover. Otherwise, write `quint/README.md` with these sections:

- How to run the checks, and the tools that they need: Quint 0.35 or later, and `jq` for the traces.
- How the replay works, with a Mermaid diagram: the random traces, the scenario traces, and the live run with `quintLiveTest`. Say how to repeat a failed live run with `QUINT_SEED`.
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

- a table of the specs, with their invariants, and for each observation the percentage of the simulation runs and of the replay traces that reached it,
- the table of mutations from phase 4,
- the seed and the result of each live run,
- the result of the commit check,
- what the specs do not cover, and what you recommend next.
