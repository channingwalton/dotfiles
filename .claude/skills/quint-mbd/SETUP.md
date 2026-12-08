# Setup

Build an executable Quint spec for each stateful component in the repository. Then replay random runs of the specs on the real code, so that the build fails when the code and its spec disagree.

If the user gave a scope with the command, such as a folder or a list of components, limit the work to that scope. Otherwise, cover the whole repository. If the user asked for specs only, skip phases 4 and 5. If the user asked only to examine the existing checks, do phase 1, report the gaps, and stop.

Extend existing checks in place. Preserve their traces wherever the spec and sampling have not changed. Run the acceptance checks through the project's actual build tasks even if the scripts already exist.

## Rules

The rules in SKILL.md apply. Also:

- Keep the production code as it is. This workflow has no requirements doc to implement.
- Stop once, after phase 1, for approval. After that, do the other phases without a stop, unless something blocks you.

## Default decisions

- **Concurrency.** Split each method into its statements, with one action for each statement, so that the steps of threads interleave. Model the lock as a variable. Add a `const USE_LOCK: bool`, and make one instance with the lock and one without it. The instance without the lock must give a counterexample. For the trace replay, make a third instance with the lock and one thread.
- **Recursive types.** Quint has no recursive types and no recursion, so use value semantics. A linked list is a Quint `List`. A tree is a map from a path (`List[Dir]`, with `type Dir = L | R`) to a node. A recursive method is a bounded `fold`.
- **Immutable components.** Value semantics cannot show a shared array or node. Keep every version that a client holds in a list, and let `step` pick the version for each operation with `nondet`. The replay then checks that each operation leaves the old versions unchanged.
- **Loops and queries.** Model each method from its code, the queries too. A loop is a bounded `fold` that repeats the loop body. A query that uses a Quint built-in in place of the loop of the code checks the built-in, not the code.
- **Failed calls.** When an operation fails without a change of state, such as a pop from an empty stack, its action is disabled in that state. A scenario test checks that the action is disabled, and the replay checks that the real call fails.
- **Numbers.** All values are `int`. A float constant is a fraction of two `int` constants.

## Phase 1: plan

1. List the Quint work that exists: the specs in `quint/`, the scripts, the report generator, the replay core or the ITF decoder, the replay suites, the build tasks and the CI steps. Compare each part with this skill: each script and the report generator with its template, each spec with phase 2, and the replay core and each replay suite with REPLAY.md. List each gap, and propose a fix for it.
2. List each stateful component that has no spec: a data structure, a state machine, a protocol, or a class with a lock. For each one, give:
   - the source file,
   - the fields that hold its state,
   - its operations,
   - the abstract model to compare it with: a list, a map, a set, or the history of calls.
3. List the code that you leave out, and the reason. Code that has no state to model stays out.
4. Apply the default decisions. Where one does not fit the code, give the reason and an alternative.
5. Name the build tool and the commit check. If the repository has no commit check, ask where the Quint checks go.
6. Ask the user for the miss chance, and recommend 1%. The miss chance is the highest chance that a new draw of random traces misses an observation that the traces must reach. A new seed, a change to a spec or a new Quint release draws the traces again, and a miss then fails the build for a reason that has nothing to do with the change. If `quint/miss-chance.sh` exists, give its value, and ask whether to keep it.
7. If phase 4 is in scope:
   - Replay every component. Leave one out only for a reason that you state, such as a state that a test cannot read.
   - Say how a test can read the private state of an object without a change to the production code: by reflection, or from a test in the same module.
   - Identify named scenarios for critical behaviour that random traces can miss, such as a shutdown completing just before a deadline. List these in the plan. Each needs `lastCall` to record actions and arguments for replay. State which guarantees depend on a real integration test or remain model-only.

Phase 1 is done when the user approves the plan and the miss chance, with the fixes to the existing work that the user accepts.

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

  Make each observation false in state 0. For a branch observation, record what the action did and check both a positive case and a near miss that reaches a similar state. Use the [branch observation and sampling patterns](PATTERNS.md#branch-observations-and-weighted-sampling).
- Scenario tests (`run` definitions) that follow the existing unit tests of the component.

`quint run` checks every `invariant` definition of the main module after every step, and counts the runs that reach each `observation` definition. An instance module that imports the spec with `.*` gets both. Declare an observation that only one instance can reach, such as an overflow that needs a small bound, in the module of that instance.
Observation definitions replace the Quint plugin’s `--witnesses` checks.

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
- every observation is false in state 0, and is reached in more than 0% of the runs (0% shows an action that never fires),
- a mutation in the spec makes an invariant fail, and the mutation is reverted.

## Phase 3: a check script

If `quint/check.sh` exists, keep its entries, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/check.sh` from this skill to `quint/check.sh`. If `quint/miss-chance.sh` does not exist, copy `templates/miss-chance.sh` there. Set `MISS_CHANCE` in it to the miss chance from phase 1: `check.sh` and `generate-traces.sh` read it there. Add the new specs to the two lists of `check.sh`:

- `INSTANCES`: each instance to simulate. Every spec file needs at least one.
- `COUNTEREXAMPLES`: each instance without the lock, and the invariants that it must break.

The comment at the top of the script says what it checks. The specs declare the invariants and the observations, so the script needs no other list.

Phase 3 is done when the script passes and rejects an omitted spec, an observation true in state 0, an observation too rare for the miss chance, an unexpected deadlock, an invariant violation and a wrong invariant name in `COUNTEREXAMPLES`. For an intentionally ending model, add an idle action guarded by its terminal state that preserves the model state. This keeps the full-length check meaningful. Replay that action as a no-op and still compare state. A project that keeps short traces must check that each short trace ends in a declared terminal state.

## Phase 4: trace replay

Read REPLAY.md and do its steps.

Phase 4 is done when every required observation is covered by the fixed random traces or a named scenario the driver actually replays, the rate run passes, the production mutations fail their intended checks, and three live runs pass. Report simulation and replay coverage separately. Compare the fixed traces before and after changes. Explain intentional differences, such as a change to the sampling distribution. When adding only `lastCall`, compare the traces with that field removed.

## Phase 5: build integration

If `quint/report.mjs` does not exist, copy `templates/report.mjs` there. If the build tool already has these tasks, keep them, and check that the replay-suite filter of `quintTraceTest` selects the new suites. Otherwise, add these tasks or targets to the build tool. Make sure that the build tool does not cache them, because they run scripts that it cannot see into. In sbt 2, put the body of each task in `Def.uncached { ... }`.

- `quintCheck` runs `quint/check.sh`.
- `quintTraces` runs `quint/generate-traces.sh`.
- `quintTraceTest` runs `quintTraces`, then only the replay suites through the manifest and receipt check.
- `quintTraceRates` runs `quint/generate-traces.sh` with `RATES=5000`. It writes no traces.
- `quintLiveTest` takes the seed from `QUINT_SEED`, or picks a random seed, and prints it. It runs `quint/generate-traces.sh` with `SEED` set to the seed and `OUT` set to a new temporary folder, then runs only the replay suites with `QUINT_TRACES` set to that folder. When it fails, it prints the seed again, with the command that repeats the run. When it ends, passed or failed, it adds the line `SEED<tab>YYYY-MM-DD HH:MM<tab>passed|failed` to `live-runs.tsv` in the report folder.
- `quintReport` runs `quintCheck`, `quintTraceTest` and `quintTraceRates` with `QUINT_REPORT` set to the report folder, a folder in the build output such as `target/quint-report`. Each script then keeps the output of its Quint runs there. Then the task runs `node quint/report.mjs` with the same `QUINT_REPORT`, which writes `index.html` in that folder: each spec with its definitions, source and results, and the live runs.

Add `quintCheck` and `quintTraceTest` to the commit check. Run `quintLiveTest`, `quintTraceRates` and `quintReport` on demand, outside the commit check: the traces of a live run change on each run, a rate run simulates each replay instance 5,000 times, and the report runs the other checks again.

If CI can install Quint and `jq`, pin Quint to the same version locally and in CI. Run `quintCheck` and generate the fixed corpus from the current specs before replay. For committed traces, also check `git diff --exit-code` on the trace folder. For generated traces, start with an empty trace output folder. If CI can only replay committed traces, document that CI does not verify that they agree with the specs.

Run `quintReport`, and open the page. Check that each spec has its section, and that the results agree with the output of the tasks. Run the actual commit check with its receipt comparison. In a temporary copy, exercise the phase 3 failure conditions and repeat the replay-instance checks for deadlocks and initial observations. Verify that a mapped scenario taking the wrong path fails generation. After a complete replay run, filter out a whole suite and run again: fresh receipts must report the omitted traces even though the runner passes the selected tests. Confirm a valid terminal run passes. Use `bash scripts/test-templates.sh` relative to the skill folder for a working example with real Quint, `jq` and Python 3. Adapt the probes to the project's tasks and test runner.

## Phase 6: documentation

If `quint/README.md` exists, keep its content, and add the new specs to each section: a row in the table, the new cases in the diagram, and what the new specs do not cover. Otherwise, write `quint/README.md` with a title, a first paragraph that says what the specs are for, and these sections. The report shows the README as its guide: it puts the sections that `AFTER_SPECS` in `quint/report.mjs` names after the specs, and the others before them. If the README uses other titles, set `AFTER_SPECS` to match.

- **Run the checks**: each task, with what it does, and the tools that they need: Quint 0.35 or later, `jq` for the traces, and Node.js for the report.
- **How the replay works**: a Mermaid diagram of the random traces, the scenario traces, and the live run with `quintLiveTest`. Say how to repeat a failed live run with `QUINT_SEED`.
- **The miss chance**: what a miss costs, and how `quintTraceRates` sets each trace count.
- **The specs**: a table with these columns: spec, source file, abstract model, main invariants.
- **What the specs do not cover**: for example exceptions, hash functions, the memory model and performance.
- **Update procedure**:
  1. Change the spec before you change the code.
  2. Run `quint/check.sh`.
  3. Change the code, and run the commit check. It writes the traces again.
  4. After a change to the actions, choices or weights of a spec, or to the Quint version, run `quintTraceRates`. For each line that it fails, change the count or the weights, and replace the comment above the `generate` line with the line that it printed.
  5. Commit the spec and code together, including the traces if the repository tracks them.
  6. When a spec seems wrong, find out why before you change it. A spec changes to agree with the intended behaviour, not with the current code.

## Final report

Give the user:

- the invariants and each observation's simulation and random replay percentages, with the named scenario where it provides the replay coverage,
- the miss chance, and the line that the rate run printed for each `generate` line,
- the production boundary and mutation results from phase 4,
- the seed and the result of each live run,
- the result of the commit check,
- the path of the report page,
- what the specs do not cover, and what you recommend next.
