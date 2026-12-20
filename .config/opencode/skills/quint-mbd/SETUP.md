# Setup

Use this workflow only for contracts selected for replay in [DECISIONS.md](DECISIONS.md). Preserve existing checks and traces where behaviour and sampling are unchanged. Do not change production code except for temporary mutations. For a specs-only request skip replay setup and record missing evidence.

## Phase 1: plan

1. Review the selected requirements and existing scripts, suites and CI. Identify gaps relative to the agreed properties, assumptions and failure histories. Compare existing tooling with the templates before proposing changes.
2. Review [PATTERNS.md](PATTERNS.md) and [REPLAY.md](REPLAY.md). Plan critical scenarios, observations, public results and integration checks. Identify limits of deterministic replay.
3. Follow project policy for the commit check and miss chance. If starting without a policy, propose where checks run and a miss chance (default 1%, see `templates/settings.sh`). Explain that this controls missing a named observation under sampling, not missing an arbitrary fault.
4. Confirm the plan once before installing new infrastructure. Reuse an approved implementation plan.

## Phase 2: check the selected designs

Apply [the model checks](DECISIONS.md#challenge-the-model) and [patterns](PATTERNS.md). Typecheck, run scenarios and simulate. Record verification results and limits. Require passing scenarios and invariants in the normal instance. Check observations start false and are reached. Investigate zero counts. Revert deliberate mutations after confirming the intended invariant detects them. Keep expected counterexamples separate from passing instances.

## Phase 3: a check script

If `quint/check.sh` exists, keep its entries, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/check.sh` from this skill to `quint/check.sh`. If `quint/settings.sh` or `quint/miss-chance.sh` does not exist, copy the template of that name there. Set `MISS_CHANCE` in `quint/settings.sh` to the miss chance from phase 1. Add the new specs to the `INSTANCES` and `COUNTEREXAMPLES` lists of `check.sh`.

`scripts/test-templates.sh`, relative to the skill folder, proves with real Quint that the template rejects each fault. If `quint/check.sh` is the template with only its two lists changed, run that script one time. Otherwise, show in a temporary copy of the project that `quint/check.sh` rejects each fault that the script tests for `check.sh`.

Phase 3 is done when `quint/check.sh` passes.

## Phase 4: trace replay

Follow [REPLAY.md](REPLAY.md) for selected specs. Check [interactions between models](DECISIONS.md#check-the-boundary-between-models) through real callers.

Compare the fixed traces before and after changes. Explain intentional differences, such as a change to the sampling distribution. When adding only `lastCall`, compare the traces with that field removed.

Phase 4 is done when every required observation is covered by the fixed random traces or a named scenario the driver actually replays, each `generate` line meets the miss chance with at most `MAX_TRACES` traces, the production mutations fail their intended checks, and three live runs pass.

## Phase 5: build integration

If `quint/report.mjs` does not exist, copy `templates/report.mjs` there, and set its `LIVE_TEST_COMMAND` to the command that runs `quintLiveTest` in the build tool. If the build tool already has these tasks, keep them, and check that the replay-suite filter of `quintTraceTest` selects the new suites. Otherwise, add these tasks or targets to the build tool, and spell each name in the style of that tool. Make sure that the build tool does not cache them, because they run scripts that it cannot see into. If [STACKS.md](STACKS.md) has a section for the build tool or the language of the project, read it.

- `quintCheck` runs `quint/check.sh`.
- `quintTraces` runs `quint/generate-traces.sh`.
- `quintTraceTest` runs `quintTraces`, then only the replay suites, through `quint/verify-replay.sh`.
- `quintLiveTest` takes the seed from `QUINT_SEED`, or picks a random seed, and prints it. It runs `quint/generate-traces.sh` with `SEED` set to the seed and `OUT` set to a new temporary folder, then runs only the replay suites with `QUINT_TRACES` set to that folder. When it fails, it prints the seed again, with the command that repeats the run. When it ends, passed or failed, it adds the line `SEED<tab>YYYY-MM-DD HH:MM<tab>passed|failed` to `live-runs.tsv` in the report folder.
- `quintCoverage` runs only the replay suites under a line coverage tool, and lists each line that the replay does not run in the files of the "Code" column of `quint/README.md`. It skips the unit tests in those files, and it deletes the coverage data of earlier runs first. It fails when a listed line is not in `quint/coverage-exclusions.txt`, and when an entry of that file matches no listed line, so that the file stays true. Each exclusion gives the file, line text, reason and named alternative test in the reason field. Record any untestable line as an explicit gap with justification. Write the script in `quint/replay-coverage.sh`. If [STACKS.md](STACKS.md) has a section for the language, it names the coverage tool.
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
- **What the specs do not cover**: for example exceptions, hash functions, the memory model and performance.
- **Update procedure**: change the spec before the code, run `quint/check.sh`, then change the code and run the commit check. Commit the spec, the code and the tracked traces together. A spec changes to agree with the intended behaviour, not with the current code.

## Final report

Give the user:

- the invariants and each observation's simulation and random replay percentages, with the named scenario where it provides the replay coverage,
- the miss chance, and the line that `quintTraces` printed for each `generate` line,
- the production boundary and mutation results from phase 4,
- the seed and the result of each live run,
- the result of the commit check,
- the path of the report page,
- what the specs do not cover, and what you recommend next.
