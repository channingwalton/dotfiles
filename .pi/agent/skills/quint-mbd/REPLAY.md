# Trace replay

Use replay for selected contracts. Derive the property from the requirement and the driver from the public interface. Record how the implementation represents each observable result, including failure reasons. Compare only when the contract makes a prediction. If several outcomes are legal, control the relevant choice or check membership in the allowed outcomes. Do not force one arbitrary schedule.

The replay has two parts:

- The **replay core**: the ITF decoder, the trace sources, the replay loop and the failure report. A project has one core, in its test code.
- A **driver** for each replayed component, in its own replay suite: its action type, its state type, and the calls on the real object.

The core replays three kinds of trace:

| Kind | Written by | Seed | Read from |
| --- | --- | --- | --- |
| Random traces | a `generate` line: `quint run --mbt` | 1 | the trace folder of the project |
| Scenario traces | a `scenarios` line: `quint test` | 1 | the trace folder of the project |
| Live traces | a live run of `generate-traces.sh` | random | the folder that `QUINT_TRACES` names |

## Steps

1. Write the traces. If `quint/generate-traces.sh` exists, keep its lines, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/generate-traces.sh`, `templates/verify-witness.sh` and `templates/verify-replay.sh` into `quint/`, and set the default of `OUT` to the trace folder of the project: a folder in its test tree, where the replay suites can read files. The comments at the top of each script give the form of its lines, its settings and each failure that it finds. Then add these lines:
   - One `generate` line for each new replayed instance. If split steps cannot be driven deterministically, use the instance with one thread, and test the interleaving separately. When a line fails the miss chance, change the sampling bounds or weights before you raise `MAX_TRACES`. Keep an observation that has no production equivalent in the simulation instance only, and document that scope.
   - One `scenarios` line for each selected test module, with the names of the required tests, so that a typo or a missing trace fails. The spec needs a `lastCall` variable, as [The last call](PATTERNS.md#the-last-call) shows. Register the scenario folder next to the random folder in the same driver, and verify that the test runner executes each named scenario.
   - `OBSERVATION=FOLDER/TEST` on the `generate` line, when a scenario is the coverage source of an observation. In the scenario module, import the observation from the same spec, and add the `// quint-mbd: witness MODULE` marker. The observation must hold at the end of the scenario, and the scenario must end with `.expect(...)`, not with a `.fail()` step: no assertion can read a variable after that step. For a branch that the scenario takes earlier, use a sticky event in the model.
   - `write_manifest` as the last line. If different jobs replay different parts of the corpus, write a manifest in each job's trace root, with IDs relative to that root.
2. Build the replay core. If the test code has a replay core, use it, and add only what the new drivers need. If the test code has only an ITF decoder, build the core around it. Otherwise, write the core from these parts, with the JSON library of the project or a new test dependency. If [STACKS.md](STACKS.md) has a section for the language or the build tool of the project, read it first.
   1. **Decoders.** Write one decoder for each encoding in [ITF.md](ITF.md), next to this file. Where the language can derive a decoder from a type, derive the decoders of records and sum types from the names of the fields and the cases, so that a driver declares a type and gets its decoder.
   2. **Lookup.** Find a variable by its full name or by the end of its name (`::ring`), and a value inside it by a path of record fields. A path reaches state that lives inside another variable, as in a spec that uses the Choreo library.
   3. **Actions.** By default, the action of a state is `mbt::actionTaken`, and its arguments are the `Some` entries of `mbt::nondetPicks`. A driver can read the actions from `lastCall` in place of these, and scenario traces need that: the tag gives the action, with a lower-case first letter, and the record in the value gives the arguments. The core decodes each action into the action type of the driver, as a sum-type value: the action name, with an upper-case first letter, is the tag, and the record of arguments is the value. An empty or unknown action name fails, with the name and the state index.
   4. **Trace sources.** List the `*.itf.json` files in the trace folder of each driver, sorted by name, and make one test for each file. When the setting `QUINT_TRACES` names a folder, read the trace folders of the drivers from there, in place of the trace folder of the project. `QUINT_TRACES` is an environment variable. If the build tool runs the tests in its own process, where a test cannot see a new environment variable, pass the value by a means that the build tool has.
   5. **Replay loop.** For each trace, call `init` with state 0. Then, for each later state, decode the action, call `step`, and compare its result with `expected`. Skip a later state that has no variables: it is a disabled action in a scenario trace, and the state stays as it was. Then call `checkQueries` and `checkRejected`, and compare `specState` with `codeState` when `comparable` is true. By default, `checkQueries` and `checkRejected` do nothing, and `comparable` is true.
   6. **Failure report.** Each failure gives the trace file, the state index, the action, its arguments, and the difference field by field.
   7. **Receipts.** At the end of each successfully replayed trace, write one file under `QUINT_RECEIPTS`, at the path of the trace relative to `QUINT_REPLAY_ROOT`. Use the file that the driver opened, and reject a file outside that root. Resolve symbolic links in both paths before you compare them: the wrapper gives the physical path, and a temporary folder can be behind a symbolic link. Write no receipts when a test runs outside the wrapper. The wrapper compares receipts only when the runner succeeds, so a test runner that reports assertion failures without throwing must still exit unsuccessfully for a failed replay.

   The core is done when each driver has no loop, no decoder and no file access of its own.
3. Write a driver for each new component, in its own replay suite. When replay suites exist, give the new suites names of the same form, so that the build task finds them. Each driver has these parts:
   1. An action type with one case for each action of the spec. The fields of a case are the arguments that the action picks.
   2. `init`: create the real object from state 0. Read the constants from `params`, not from a copy in the test.
   3. `step`: call the operation that the action names, with its arguments. For a spec with split steps, call the method at the action that starts the call, and return its result at the action that ends the call.
   4. `expected`: the result that the spec records: the last entry of a call history, the `impl` field of `lastCall`, or none.
   5. `specState` and `codeState`: project both sides to the smallest common observable state. Keep every required distinction. Translate representations without recomputing production decisions. Defer only values genuinely unavailable during a split call and compare them when available.
   6. `checkQueries`: compare relevant public queries at the specified boundaries. Include edge values and invalid arguments where defined.
   7. `checkRejected`: exercise disabled calls that the interface must reject. Check the specific rejection and absence of forbidden effects. Include invalid arguments outside generated values.
   8. For immutable versions, keep old handles and compare their observable results after later operations.
4. Prefer responses, queries, emitted events and persisted records. Use private fields only when no suitable observable exists. Explain the need and limits. Compare the environment actions in the spec with the abilities of each fake in both directions. Exercise delays, late effects and failures where allowed. Record discrepancies and cover them through the real boundary or mark a gap.
5. Run the replays:
   1. Run the replay test command through `bash quint/verify-replay.sh MANIFEST TEST_COMMAND [ARGS...]`, for the full check and for filtered or live replay tasks. When a replay fails, find out whether the spec or the code is wrong before you change either.
   2. Do three live runs with new seeds. Generate with `SEED` and an isolated `OUT`, then run the same drivers with `QUINT_TRACES` set to that output. Print the seed and the command that repeats the run. Live generation can set `CHECK_REPLAY_COVERAGE=0`, because the fixed corpus already gates coverage. Keep all replay assertions and required scenario checks active. Record each seed and its result.
6. Test the replay with at least one fault per claimed property and per required distinction. Include [caller mutations](DECISIONS.md#check-the-boundary-between-models) where applicable. For each fault:
   1. Name the production entry point that the driver calls, and list the dependency or scheduler behaviour that the test code (the driver and its fakes) supplies. A fake can provide a timer event or input. A production guard or state change that a fake implements is outside the coverage of the replay.
   2. Put a small fault in that production rule, such as removing the stale-generation check. Run the unit tests and the replay suite. For a critical mapped observation, show that the named scenario catches the fault at a production assertion. Record the failing test and the assertion that caught it, then revert the mutation. A failing build or an unrelated assertion does not establish replay coverage.
   3. Make sure that each run executes the code with the fault, not a cached build of the code before it (compiled output or bytecode). Two mutations that give the same failure are a sign of a stale build.
   4. Run the tests of each mutation with a time limit, because a fault in a lock or a loop can block the test runner. A timeout shows no assertion, so it does not establish replay coverage: use another fault for that rule.
   5. If the mutation survives because the test code supplies the rule, use a focused test through the real boundary. If that is impractical, mark the rule as model-only, with its reason.

   Report the rule, production entry point, substitutions, mutation, and which test caught it.
