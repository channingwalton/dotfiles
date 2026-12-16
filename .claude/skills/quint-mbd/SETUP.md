# Setup

Build an executable Quint spec for each stateful component in the repository. Then replay random runs of the specs on the real code, so that the build fails when the code and its spec disagree.

If the user gave a scope with the command, such as a folder or a list of components, limit the work to that scope. Otherwise, cover the whole repository. If the user asked for specs only, skip phases 4 and 5. If the user asked only to examine the existing checks, do phase 1, report the gaps, and stop.

Extend existing checks in place. Preserve their traces wherever the spec and sampling have not changed.

## Rules

The rules in SKILL.md apply. Also:

- Keep the production code as it is. This workflow has no requirements doc to implement.
- Stop once, after phase 1, for approval. After that, do the other phases without a stop, unless something blocks you.
- Each template in `templates/` documents itself: the comments at its top give its entries, its settings and each failure that it finds. Read them when you copy a template.

## Phase 1: plan

1. List the Quint work that exists: the specs in `quint/`, the scripts, the report generator, the replay core or the ITF decoder, the replay suites, the build tasks and the CI steps. Compare each part with this skill: each script and the report generator with its template, each spec with PATTERNS.md, and the replay core and each replay suite with REPLAY.md. List each gap, and propose a fix for it.
2. List each stateful component that has no spec: a data structure, a state machine, a protocol, or a class with a lock. For each one, give:
   - the source file,
   - the fields that hold its state,
   - its operations,
   - the abstract model to compare it with: a list, a map, a set, or the history of calls.
3. List the code that you leave out, and the reason. Code that has no state to model stays out.
4. Read PATTERNS.md, next to this file, and apply its [default decisions](PATTERNS.md#default-decisions). Where one does not fit the code, give the reason and an alternative.
5. Name the build tool and the commit check. If the repository has no commit check, ask where the Quint checks go.
6. Ask the user for the miss chance, and recommend 1%. Explain it with the comment on `MISS_CHANCE` in `templates/settings.sh`. If `quint/settings.sh` exists, give its value, and ask whether to keep it.
7. If phase 4 is in scope:
   - Replay every component. Leave one out only for a reason that you state, such as a state that a test cannot read.
   - Say how a test can read the private state of an object without a change to the production code, by a means that the language gives, such as reflection or a test in the same module or package.
   - Identify named scenarios for critical behaviour that random traces can miss, such as a shutdown completing just before a deadline. List these in the plan. Each needs `lastCall` to record actions and arguments for replay. State which guarantees depend on a real integration test or remain model-only.

Phase 1 is done when the user approves the plan and the miss chance, with the fixes to the existing work that the user accepts.

## Phase 2: a spec for each component

Give each spec the parts in [The parts of a spec](PATTERNS.md#the-parts-of-a-spec). After each change, run `quint typecheck`, then `quint run`.

A spec is done when:

- it typechecks, and its scenario tests pass,
- `quint run` finds no violation of an invariant,
- every observation is false in state 0, and is reached in more than 0% of the runs (0% shows an action that never fires),
- a mutation in the spec makes an invariant fail, and the mutation is reverted.

## Phase 3: a check script

If `quint/check.sh` exists, keep its entries, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/check.sh` from this skill to `quint/check.sh`. If `quint/settings.sh` or `quint/miss-chance.sh` does not exist, copy the template of that name there. Set `MISS_CHANCE` in `quint/settings.sh` to the miss chance from phase 1. Add the new specs to the `INSTANCES` and `COUNTEREXAMPLES` lists of `check.sh`.

`scripts/test-templates.sh`, relative to the skill folder, proves with real Quint that the template rejects each fault. If `quint/check.sh` is the template with only its two lists changed, run that script one time. Otherwise, show in a temporary copy of the project that `quint/check.sh` rejects each fault that the script tests for `check.sh`.

Phase 3 is done when `quint/check.sh` passes.

## Phase 4: trace replay

Read REPLAY.md and do its steps.

Compare the fixed traces before and after changes. Explain intentional differences, such as a change to the sampling distribution. When adding only `lastCall`, compare the traces with that field removed.

Phase 4 is done when every required observation is covered by the fixed random traces or a named scenario the driver actually replays, each `generate` line meets the miss chance with at most `MAX_TRACES` traces, the production mutations fail their intended checks, and three live runs pass.

## Phase 5: build integration

If `quint/report.mjs` does not exist, copy `templates/report.mjs` there, and set its `LIVE_TEST_COMMAND` to the command that runs `quintLiveTest` in the build tool. If the build tool already has these tasks, keep them, and check that the replay-suite filter of `quintTraceTest` selects the new suites. Otherwise, add these tasks or targets to the build tool, and spell each name in the style of that tool. Make sure that the build tool does not cache them, because they run scripts that it cannot see into. If [STACKS.md](STACKS.md) has a section for the build tool or the language of the project, read it.

- `quintCheck` runs `quint/check.sh`.
- `quintTraces` runs `quint/generate-traces.sh`.
- `quintTraceTest` runs `quintTraces`, then only the replay suites, through `quint/verify-replay.sh`.
- `quintLiveTest` takes the seed from `QUINT_SEED`, or picks a random seed, and prints it. It runs `quint/generate-traces.sh` with `SEED` set to the seed and `OUT` set to a new temporary folder, then runs only the replay suites with `QUINT_TRACES` set to that folder. When it fails, it prints the seed again, with the command that repeats the run. When it ends, passed or failed, it adds the line `SEED<tab>YYYY-MM-DD HH:MM<tab>passed|failed` to `live-runs.tsv` in the report folder.
- `quintCoverage` runs only the replay suites under a line coverage tool, and lists each line that the replay does not run in the files of the "Code" column of `quint/README.md`. It skips the unit tests in those files, and it deletes the coverage data of earlier runs first. It fails when a listed line is not in `quint/coverage-exclusions.txt`, and when an entry of that file matches no listed line, so that the file stays true. Each entry of the file gives a file, the text of the line, and the reason why the spec does not reach it. Write the script in `quint/replay-coverage.sh`. If [STACKS.md](STACKS.md) has a section for the language, it names the coverage tool.
- `quintReport` runs `quintCheck` and `quintTraceTest` with `QUINT_REPORT` set to the report folder: a folder that git ignores, in the build output of the project if it has one. Then it runs `node quint/report.mjs` with the same `QUINT_REPORT`, which writes `index.html` there. When a check fails, the task still writes the page, so that the page shows the failure. Then the task fails.

Add `quintCheck` and `quintTraceTest` to the commit check. Run `quintLiveTest`, `quintCoverage` and `quintReport` on demand, outside the commit check: the traces of a live run change on each run, and the report runs the other checks again. Measure the time that `quintTraces` adds to the commit check, and give it in the build file, next to the task.

If CI can install Quint and `jq`, pin Quint to the same version locally and in CI. Run `quintCheck` and generate the fixed corpus from the current specs before replay. For committed traces, also check `git diff --exit-code` on the trace folder. For generated traces, start with an empty trace output folder. If CI can only replay committed traces, document that CI does not verify that they agree with the specs.

Then do these acceptance checks:

1. Run `quintReport`, and open the page. Check that each spec has its section, and that the results agree with the output of the tasks.
2. Run the commit check itself, with its receipt comparison.
3. Do these probes in a temporary copy of the project, through the build tasks. `scripts/test-templates.sh` has a working example of each probe. Each probe must fail with the message given:
   - A `generate` line for an instance that has a deadlock: "shortest replay has N states, expected M".
   - A `generate` line for an instance that has an observation that holds in state 0: "an observation holds in state 0".
   - A scenario that a `generate` line maps to an observation, changed so that it does not reach the observation: "TEST does not witness OBSERVATION".
   - A replay with one whole suite filtered out, after a complete replay run: "Quint replay receipts do not match the manifest", with the omitted traces, although the test runner passes the selected tests.
4. If a spec has a terminal state, confirm that `quintCheck` passes for it.

## Phase 6: documentation

If `quint/README.md` exists, keep its content, and add the new specs to each section. Otherwise, write `quint/README.md` with a title, a first paragraph that says what the specs are for, and the sections below. The report shows the README as its guide: it puts the sections that `AFTER_SPECS` in `quint/report.mjs` names after the specs, and the others before them. If the README uses other titles, set `AFTER_SPECS` to match.

- **Run the checks**: each task, with what it does, and the tools that they need: Quint 0.35 or later, `jq` for the traces, and Node.js for the report.
- **How the replay works**: a Mermaid diagram of the random traces, the scenario traces, and the live run. Say how to repeat a failed live run with `QUINT_SEED`.
- **The miss chance**: what a miss costs, how each build calculates the trace count of each `generate` line, and the settings in `settings.sh`.
- **The specs**: a table with these columns: spec, source file, abstract model, main invariants.
- **Assumptions**: for each spec, the assumptions that the user confirmed. The spec-to-code workflow adds to this section.
- **Mutations**: a table with these columns: mutation, unit tests, replay. Add a row for each production mutation from phase 4.
- **What the specs do not cover**: for example exceptions, hash functions, the memory model and performance.
- **Update procedure**: change the spec before the code, run `quint/check.sh`, then change the code and run the commit check. Commit the spec, the code and the tracked traces together. A spec changes to agree with the intended behaviour, not with the current code.

## Agent instructions

Find the agent instructions file of the project: `AGENTS.md` if it exists, otherwise `CLAUDE.md`. If the file has no `## Quint specs` section, offer to add `templates/agents-section.md` to it, in the final report. If neither file exists, offer to make `AGENTS.md`. When the user accepts:

1. Replace `QUINT_CHECK_COMMAND`, `QUINT_TRACE_TEST_COMMAND` and `QUINT_COVERAGE_COMMAND` with the commands that run `quintCheck`, `quintTraceTest` and `quintCoverage` in the build tool.
2. If the table of specs in `quint/README.md` gives the source files in a column with another title, change "Source file" to that title.
3. Append the section to the end of the file.

## Final report

Give the user:

- the invariants and each observation's simulation and random replay percentages, with the named scenario where it provides the replay coverage,
- the miss chance, and the line that `quintTraces` printed for each `generate` line,
- the production boundary and mutation results from phase 4,
- the seed and the result of each live run,
- the result of the commit check,
- the path of the report page,
- what the specs do not cover, and what you recommend next,
- the offer to add the Quint specs section to the agent instructions, if [Agent instructions](#agent-instructions) applies.
