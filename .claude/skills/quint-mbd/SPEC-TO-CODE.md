# Spec to code

Take a requirements doc to a Quint spec, then to code that agrees with the spec. The input is the doc that the argument names, such as `docs/002.md`. For the next doc, take the doc that has no spec in `quint/` yet, and say which doc you took.

The output has three parts:

- a Quint spec of the behaviour that the doc describes,
- the code that implements that behaviour,
- a commit check that passes, with a replay that shows that the code and the spec agree.

The spec is the ground truth. The code follows the spec, and the spec follows the doc.

## Rules

The rules in SKILL.md apply. Also:

- The project already has the Quint checks that the setup workflow makes:
  - `quint/check.sh` and `quint/generate-traces.sh`,
  - a replay core, and one replay suite for each spec,
  - the build tasks `quintCheck`, `quintTraces`, `quintTraceRates`, `quintTraceTest` and `quintLiveTest`, and `quintReport` if the project has it. The build tool can spell these names in its own style, such as `just quint-check`. Find them in the build configuration.
- Check the tools before stage 1: `quint`, `jq`, and the build tool and toolchain of the project. If the project has a doctor task, use it.
- Run the tools through the build tasks, because the build tasks find them. Keep `PATH` as it is.
- Run every check through a build task: `quintCheck`, `quintTraces`, `quintTraceRates`, `quintTraceTest`, the commit check, and the mutation task if the project has one.
- The specs, traces and tests of the existing docs must still pass. A committed trace can change only when the spec change for this doc causes the change.

## Stage 1: clarify

Stage 1 has the one stop for the user.

1. Read the doc. Use the from-requirements intake of the quint:quint-modeling skill to find the entities, the operations, the properties, and the assumptions that the doc does not state.
2. Find each question that the doc leaves open and that changes the model. Ask all of these questions in one `AskUserQuestion` call. They can be about:
   - the scope,
   - the granularity,
   - the behaviour that the doc does not mention, such as other methods, errors, bad input and limits,
   - the shape of the state.
3. Record each answer as an assumption in the header of the spec and in `quint/README.md`.
4. Show the type sketch: the types, the `var` definitions, the actions, the invariants and the observations. Also show the plan for the code: the entry points, the components and the state.
5. Get the approval of the user. After the approval, do the other stages without a stop, except in the cases that [When to stop and ask](#when-to-stop-and-ask) lists.

Stage 1 is done when the user approves the type sketch and the plan for the code.

## Stage 2: model

Follow the spine of the quint:quint-modeling skill, the shapes in PATTERNS.md, and the conventions of the existing specs in `quint/`.

1. Write `quint/<name>.qnt` with these parts:
   - a header comment,
   - the `const` and `var` definitions,
   - `lastCall` and `params`. Every action keeps `params`.
   - an action with a guard for each operation,
   - a `step` action that is an `any { ... }` expression, so that `mbt::actionTaken` names the leaf action,
   - the `invariant` and `observation` definitions,
   - an instance module with small constants.
2. Write the scenario tests in `quint/<name>_test.qnt`:
   - Import the spec with the same constants as the instance module.
   - Use `.expect(...)` for each assertion. An `all { }` step adds a state, and the replay reads that state as a call.
   - Use `.fail()` to test a disabled action.
3. Add the instance to `INSTANCES` in `quint/check.sh`.
4. Add `generate` and `scenarios` lines to `quint/generate-traces.sh`. Cover each required observation with the fixed random corpus or a named scenario that asserts it. See [trace replay](REPLAY.md#steps).
5. Put each disabled behaviour that the code must still reject in a `params` set. The driver replays that set, as `checkRejected` does in an existing driver.
6. Run `quintCheck` until it passes: the typecheck, the scenario tests, no violation, every observation reached often enough for the miss chance, and no deadlock.
7. Put one mutation in the spec, and make sure that `quintCheck` fails. Then revert the mutation.

Stage 2 is done when `quintCheck` passes, and the spec mutation made it fail.

## Stage 3: traces

Run `quintTraceRates`. For each new `generate` line, and for each line that it fails, set the count or the weights, and put the line that it printed as a comment above the `generate` line. Then run `quintTraces`. The script fails for any required observation with neither random coverage nor a generated named scenario. Use the project's trace policy for generated or committed files. In stage 4, confirm the replay task actually executes those named scenarios.

Stage 3 is done when `quintTraceRates` and `quintTraces` pass.

## Stage 4: code

1. Implement the doc in the production code. Follow the layout of the existing features.
2. Add unit tests that follow the examples in the doc.
3. Write a replay suite for the spec. Copy an existing suite, and give the new suite a name of the same form, so that `quintTraceTest` finds it. The suite has these parts, with the names that the existing suites use:
   - an action type with one case for each action of the spec,
   - `init`, `step` and `expected`,
   - `specState` and `codeState`,
   - `checkRejected` and `checkQueries`.

   REPLAY.md describes the replay core and the parts of a driver.
4. If the build configuration registers the existing suites, register the new suite in the same way.
5. Keep the replay core as it is, unless the new spec needs something that the core does not have. Then extend the core in a generic way, and make sure that the existing drivers still pass.
6. Read private state as the existing drivers do: through the public API, from a test in the same module, or by reflection.
7. Run the commit check until it passes.

Stage 4 is done when the commit check passes and the fresh receipt set matches the generated trace manifest.

## Stage 5: show that the checks find faults

1. Make at least three mutations for each new behaviour: a wrong value, a wrong branch or boundary, and an extra behaviour on a rejected input.
2. If the project has a mutation task, read its usage, then use it for each mutation. Before the task replaces text, make sure that the old text occurs exactly once in the file. A doc comment can contain the same text.
3. If the project has no mutation task, put each fault in the code by hand. Run the unit tests and the replay suite, then revert the fault.
4. Check that each mutation fails the intended production assertion. If the harness provides that rule, use a focused test through the real boundary or explicitly report it as model-only, following [trace replay](REPLAY.md#steps). If the production entry point ran, strengthen the spec, driver or traces until the mutation is caught.
5. Run `quintLiveTest` three times, each time with a different seed in `QUINT_SEED`.

Stage 5 is done when the intended replay or focused production tests catch the mutations for the rules claimed as verified, any model-only rules are recorded, and the three live runs pass.

## Stage 6: document and report

1. Update `quint/README.md`: the row of the spec in the table, the notes about the replay, what the spec does not cover, and the assumptions.
2. If the root `README.md` lists the API, update it.
3. If the project has `quintReport`, run it.
4. Give the user a report with:
   - the assumptions that you asked about, and the answers,
   - for each spec, its invariants, and for each observation the percentage of the simulation runs and of the replay traces that reached it,
   - the line that the rate run printed for each new or changed `generate` line,
   - the table of mutations, with these columns: mutation, unit tests, replay,
   - the seed and the result of each live run,
   - the result of the commit check,
   - the path of the report page, if step 3 made one,
   - what the work does not cover, and the next doc that you recommend.

## When to stop and ask

Stop only in these cases, and give the evidence:

- The project has no Quint checks: it has no `quint/check.sh` or no replay core. Stop before stage 1, and offer to do the setup workflow (SETUP.md) first.
- A replay fails, and the doc does not say whether the spec or the code is correct. Read the doc before you stop. If the doc decides, correct the side that disagrees with the doc. Never change the spec to agree with code that is wrong.
- The doc contradicts itself or an earlier doc.
- A check still fails after two attempts to correct the same failure.
- A tool is missing, and the doctor task cannot install it, or the project has no doctor task. Say what to install.
