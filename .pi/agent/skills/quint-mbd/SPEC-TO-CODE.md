# Spec to code

Take a requirements doc to a Quint spec, then to code that agrees with the spec. The input is the doc that the argument names, such as `docs/002.md`. For the next doc, take the doc with the lowest number that no spec implements yet, and say which doc you took. The header comment of each spec names the docs that it implements.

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
  - the build tasks `quintCheck`, `quintTraces`, `quintTraceTest` and `quintLiveTest`, and `quintReport` if the project has it. The build tool can spell these names in its own style, such as `just quint-check`. Find them in the build configuration.
- Check the tools before stage 1: `quint`, `jq`, and the build tool and toolchain of the project. If the project has a doctor task, use it.
- Run every tool and check through a build task: `quintCheck`, `quintTraces`, `quintTraceTest`, the commit check, and the mutation task if the project has one. The build tasks find the tools, so keep `PATH` as it is.
- The specs, traces and tests of the existing docs must still pass. A committed trace can change only when the spec change for this doc causes the change.

## Stage 1: clarify

Stage 1 has the one stop for the user.

1. Read the doc. Use the from-requirements intake of the quint:quint-modeling skill to find the entities, the operations, the properties, and the assumptions that the doc does not state.
2. Find each question that the doc leaves open and that changes the model. Ask all of these questions together, before you continue. Use the question tool of the agent if it has one, such as `AskUserQuestion`. Use more than one call when one call cannot hold all the questions. They can be about:
   - the scope,
   - the granularity,
   - the behaviour that the doc does not mention, such as other methods, errors, bad input and limits,
   - the shape of the state.
3. Record each answer as an assumption in the header of the spec and in the Assumptions section of `quint/README.md`.
4. Show the type sketch: the types, the `var` definitions, the actions, the invariants and the observations. Also show the plan for the code: the entry points, the components and the state. Say whether the doc needs a new spec or changes an existing spec.
5. Get the approval of the user. After the approval, do the other stages without a stop, except in the cases that [When to stop and ask](#when-to-stop-and-ask) lists.

Stage 1 is done when the user approves the type sketch and the plan for the code.

## Stage 2: model

Follow the spine of the quint:quint-modeling skill, and read PATTERNS.md, next to this file.

1. If the doc changes a component that has a spec, change that spec and its test file. Otherwise, write `quint/<name>.qnt` and `quint/<name>_test.qnt` with the parts in [The parts of a spec](PATTERNS.md#the-parts-of-a-spec), with `lastCall` and `params`. In both cases, name the doc in the header comment of the spec.
2. For a new instance, add it to `INSTANCES` in `quint/check.sh`. For an existing instance, keep its line.
3. For a new instance, add `generate` and `scenarios` lines to `quint/generate-traces.sh`. For an existing instance, change its lines only where the doc needs a change, such as a new scenario name or a new mapping of an observation. Cover each required observation with the fixed random corpus or a named scenario that asserts it. See [trace replay](REPLAY.md#steps).
4. Find each call that the spec disables and that the code must still reject, such as a bad input. Put its arguments in a value set in `params`. Then `checkRejected` in the driver calls the real operation with each value, as an existing driver shows.
5. Run `quintCheck` until it passes.
6. Put one mutation in the spec, and make sure that `quintCheck` fails. Then revert the mutation.

Stage 2 is done when `quintCheck` passes, and the spec mutation made it fail.

## Stage 3: traces

Run `quintTraces` until it passes. Its failure messages say what to change. Use the project's trace policy for generated or committed files. In stage 4, confirm that the replay task executes the named scenarios. For a changed spec, compare its committed traces before and after the change, and explain each difference. See the rule about committed traces in [Rules](#rules).

Stage 3 is done when `quintTraces` passes.

## Stage 4: code

1. Implement the doc in the production code. Follow the layout of the existing features.
2. Add unit tests that follow the examples in the doc.
3. For a changed spec, extend its driver. For a new spec, write a replay suite. Copy an existing suite, and give the new suite a name of the same form, so that `quintTraceTest` finds it. Give it the parts of a driver in [REPLAY.md step 3](REPLAY.md#steps), with the names that the existing suites use.
4. If the build configuration registers the existing suites, register the new suite in the same way.
5. Keep the replay core as it is, unless the new spec needs something that the core does not have. Then extend the core in a generic way, and make sure that the existing drivers still pass.
6. Read private state as the existing drivers do: through the public API, from a test in the same module, or by reflection.
7. Run the commit check until it passes.

Stage 4 is done when the commit check passes and the fresh receipt set matches the generated trace manifest.

## Stage 5: show that the checks find faults

1. Make at least three mutations for each new behaviour: a wrong value, a wrong branch or boundary, and an extra behaviour on a rejected input.
2. If the project has a mutation task, read its usage, then use it for each mutation. Before the task replaces text, make sure that the old text occurs exactly once in the file. A doc comment can contain the same text.
3. If the project has no mutation task, put each fault in the code by hand. Run the unit tests and the replay suite, then revert the fault.
4. Check that each mutation fails at an assertion that checks the rule that the mutation breaks. A failed build or an unrelated assertion does not count. When a mutation survives, find the cause, and follow [trace replay](REPLAY.md#steps):
   - If the test code (the driver and its fakes) supplies the rule in place of the production code, use a focused test through the real boundary. If that is not practical, report the rule as model-only, with the reason.
   - If the production code with the fault ran, and no check found the fault, make the spec, the driver or the traces stronger until a check finds it.
5. Run `quintLiveTest` three times, each time with a different seed in `QUINT_SEED`.

Stage 5 is done when the intended replay or focused production tests catch the mutations for the rules claimed as verified, any model-only rules are recorded, and the three live runs pass.

## Stage 6: document and report

1. Update `quint/README.md`: the row of the spec in the table, the notes about the replay, what the spec does not cover, and the Assumptions section.
2. If the root `README.md` lists the API, update it.
3. If the project has `quintReport`, run it.
4. Give the user a report with:
   - the assumptions that you asked about, and the answers,
   - for each spec, its invariants, and for each observation the percentage of the simulation runs and of the replay traces that reached it,
   - the line that `quintTraces` printed for each new or changed `generate` line,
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
