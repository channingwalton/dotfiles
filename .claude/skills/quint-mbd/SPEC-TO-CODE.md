# Spec to code

Use the requested document. For the next doc, find the lowest numbered document with outstanding implementation or verification work using the matrix and the code. A document can be complete without a Quint spec.

Requirements govern the design. Maintained specs govern the behaviours they model.

## Rules

The rules in SKILL.md apply. Also:

- Check the tools and tasks required by the chosen methods. Use [SETUP.md](SETUP.md) for missing replay infrastructure only when a maintained spec needs it.
- Use project build tasks where available. Isolate design experiments from maintained checks.
- The specs, traces and tests of the existing docs must still pass. A committed trace can change only when the spec change for this doc causes the change.

## Stage 1: clarify

Stage 1 has the one stop for the user.

1. Apply [DECISIONS.md](DECISIONS.md) to each affected rule, including interactions with earlier documents. Show the proposed matrix entries and implementation plan. Identify what each other party can change.
2. Ask together about unresolved requirements or assumptions that affect the decision. Record agreed assumptions and unverified premises separately in the matrix and model header when applicable.
3. Get approval for the plan, including the property, failure sequence, replay choice and type sketch for any models.

For conventional checks go to stage 4. For every model follow [Challenge the model](DECISIONS.md#challenge-the-model) and [Link the model to reality](DECISIONS.md#link-the-model-to-reality) before implementation. For experiments and lasting contracts without replay, take the selected checks and regressions directly to stage 4. Stages 2–3, stage 4 steps 3–5 and replay-specific parts of testing and reporting apply only to contracts selected for replay. Preserve existing project checks in all cases.

## Stage 2: model

Use [PATTERNS.md](PATTERNS.md) for the replay conventions.

1. Update a spec if its contract changes. For a new contract write `quint/<name>.qnt` and `quint/<name>_test.qnt`. Name the requirement and supply replay metadata as needed.
2. For a new instance, add it to `INSTANCES` in `quint/check.sh`, and add `generate` and `scenarios` lines to `quint/generate-traces.sh`, as [REPLAY.md step 1](REPLAY.md#steps) shows. For an existing instance, change its lines only where the doc needs a change, such as a new scenario name or a new mapping of an observation.
3. Find each call that the spec disables and that the code must still reject, such as a bad input. Put its arguments in a value set in `params`, for `checkRejected` in the driver.
4. Run `quintCheck` until it passes.
5. Put one mutation in the spec, and make sure that `quintCheck` fails. Then revert the mutation.

Stage 2 is done when `quintCheck` passes, and the spec mutation made it fail.

## Stage 3: traces

Run `quintTraces` until it passes. Its failure messages say what to change. Use the project's trace policy for generated or committed files. For a changed spec, compare its committed traces before and after the change, and explain each difference.

Stage 3 is done when `quintTraces` passes.

## Stage 4: code

1. Implement the doc in the production code. Follow the layout of the existing features.
2. Add and run the selected conventional checks and regressions from experiments. Record findings and close experiments when their implementation evidence exists.
3. For replay contracts extend or add a suite following [REPLAY.md](REPLAY.md#steps). Prefer public observables.
4. If the build configuration registers the existing suites, register the new suite in the same way.
5. Keep the replay core as it is, unless the new spec needs something that the core does not have. Then extend the core in a generic way, and make sure that the existing drivers still pass.
6. Run the project's checks. For replay confirm the task executes the named scenarios.

Stage 4 is done when the project's checks pass and, for replay, the fresh receipt set matches the generated trace manifest.

## Stage 5: show that the checks find faults

1. For each new or changed property and each distinction it requires, test at least one fault. Include boundaries and rejected calls where applicable. Follow [REPLAY.md step 6](REPLAY.md#steps) for replay. Use named conventional tests for unmodelled rules. Revert each fault immediately. If it survives, strengthen the appropriate check or report the gap.
2. Check [interactions between models](DECISIONS.md#check-the-boundary-between-models), including mutations of the caller.
3. For changed replay suites run `quintLiveTest` with three distinct seeds. Review fallible calls, early returns and new readers. Name the action, rejection or conventional test that covers each one.
4. Follow project policy on coverage. Extend replay for uncovered contract behaviours. For new or changed exclusions record a reason and exact alternative test name. Check it exercises the line or mark "no test" with a reason and an open gap.

Stage 5 is done when the intended checks catch the faults for each claimed behaviour, the required live runs pass, and all remaining gaps are recorded without a verification claim.

## Stage 6: document and report

1. Update the verification matrix with decisions, actual checks, assumptions, limits and gaps. Update `quint/README.md` for affected specs. Apply only relevant reporting steps below.
2. If the root `README.md` lists the API, update it.
3. For replay changes run `quintReport` if available.
4. Give the user a report with:
   - the assumptions that you asked about, and the answers,
   - for each spec, its invariants, and for each observation the percentage of the simulation runs and of the replay traces that reached it,
   - the line that `quintTraces` printed for each new or changed `generate` line,
   - the table of mutations, with these columns: mutation, unit tests, replay,
   - the seed and the result of each live run,
   - the gaps of stage 5: for each, the spec action or the rejected call that now reaches it, or the reason why the spec does not,
   - the result of the commit check,
   - the path of the report page, if step 3 made one,
   - what the work does not cover, and the next doc that you recommend.

## When to stop and ask

Stop only in these cases, and give the evidence:

- The specification appears wrong or the requirement leaves a mismatch unresolved. Follow the project's review policy. Never change a spec to match faulty code.
- The doc contradicts itself or an earlier doc.
- A check still fails after two attempts to correct the same failure.
- A tool is missing, and the doctor task cannot install it, or the project has no doctor task. Say what to install.
