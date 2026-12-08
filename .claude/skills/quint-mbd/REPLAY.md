# Trace replay

Phase 4 of the setup workflow (SETUP.md). Record runs of each spec, replay them on the real code, and compare the code with the spec after each step.

The replay has two parts:

- The **replay core**: the ITF decoder, the trace sources, the replay loop and the failure report. A project has one core, in its test code.
- A **driver** for each replayed component, in its own replay suite: its action type, its state type, and the calls on the real object.

The core replays three kinds of trace:

| Kind | Written by | Seed | Read from |
| --- | --- | --- | --- |
| Random traces | a `generate` line: `quint run --mbt` | 1 | the test resources |
| Scenario traces | a `scenarios` line: `quint test` | 1 | the test resources |
| Live traces | a live run of `generate-traces.sh` | random | the folder that `QUINT_TRACES` names |

## Steps

1. Write the traces. If `quint/generate-traces.sh` exists, keep its lines, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/generate-traces.sh`, `templates/verify-witness.sh` and `templates/verify-replay.sh` into `quint/`. Set the default of `OUT` to the test resources folder of the project. Then add these lines:
   - One `generate` line for each new replayed instance. If split steps cannot be driven deterministically, use the instance with one thread and test interleaving separately. The generator checks full-length traces and observations false at initialisation for every replay instance. The fixed corpus must reach every required observation, and its chance of a miss must be at most the miss chance. Set the trace count of each line from a rate run: `RATES=5000 bash quint/generate-traces.sh` simulates each replay instance 5,000 times and writes no traces. For each line, it prints the chance of a miss and the number of traces that meets the miss chance. Put each printed line as a comment above its `generate` line. To meet the miss chance, prefer adjusting the sampling bounds or weights to raising the count. Map an observation that random traces cannot reach to a scenario. Keep observations with no production equivalent in the simulation instance and document that scope.
   - One `scenarios` line for each selected test module, before any `generate` line that refers to it. Pass the required test names to `scenarios` so a typo or a missing trace fails. The spec needs a `lastCall` variable, as [The last call](PATTERNS.md#the-last-call) shows. Register the scenario folder alongside the random folder in the same driver and verify that the test runner executes the named scenario.
   - When a deterministic scenario is the coverage source, pass `OBSERVATION=FOLDER/TEST` after the trace and step counts on `generate` (use `""` for either default). Import the observation from the same spec in the scenario module, and add a `// quint-mbd: witness MODULE` marker inside that module. The witness verifier inserts `TEST.expect(OBSERVATION)` at the marker in a temporary copy beside the source file, runs it with the original seed, and compares the resulting state sequence with the trace used for replay. The observation must hold at the scenario's end. Use a sticky event in the model for a branch taken earlier. A same-named test that follows a different path fails this check.
   - Finish the script with `write_manifest` to list the generated traces by path relative to `OUT`. If different jobs replay different parts of the corpus, write a manifest in each job's trace root using IDs relative to that root.

   Use the project's chosen trace layout. CI either regenerates the corpus from the pinned Quint version before running the tests or replays the committed corpus. See [build integration](SETUP.md#phase-5-build-integration).
2. Build the replay core. If the test code has a replay core, use it, and add only what the new drivers need. If the test code has only an ITF decoder, build the core around it. Otherwise, write the core from these parts. Use the JSON library of the project, or add one as a test dependency.
   1. **Decoders.** Write one decoder for each ITF encoding in [ITF format](#itf-format). Derive the decoders of records and sum types from the names of the fields and the cases, so that a driver declares a type and gets its decoder.
   2. **Lookup.** Find a variable by its full name or by the end of its name (`::ring`), and a value inside it by a path of record fields. A path reaches state that lives inside another variable, as in a spec that uses the Choreo library.
   3. **Actions.** By default, the action of a state is `mbt::actionTaken`, and its arguments are the `Some` entries of `mbt::nondetPicks`. A driver can name an action variable in place of these, such as `lastCall`: the tag gives the action, with a lower-case first letter, and the record in the value gives the arguments. Scenario traces need the action variable. State 0 is always `init`. The core decodes each action into the action type of the driver, as a sum-type value: the action name, with an upper-case first letter, is the tag, and the record of arguments is the value. An empty or unknown action name fails, with the name and the state index.
   4. **Trace sources.** List the `*.itf.json` files in the trace folder of each driver, sorted by name, and make one test for each file. When the setting `QUINT_TRACES` names a folder, read the trace folders of the drivers from there, in place of the test resources. `QUINT_TRACES` is an environment variable, or a system property when the build tool runs the tests in its own process (sbt without `fork`).
   5. **Replay loop.** For each trace, call `init` with state 0. Then, for each later state, decode the action, call `step`, and compare its result with `expected`. Skip a later state that has no variables: it is a disabled action in a scenario trace (see [ITF format](#itf-format)), and the state stays as it was. Then call `checkQueries` and `checkRejected`, and compare `specState` with `codeState` when `comparable` is true. Each driver gives these functions:
      - `init(state)`: create the real object, with the constants from `params`.
      - `step(action)`: call the real operation, and return its result.
      - `expected(action, state)`: the result that the spec records for the action, or none.
      - `specState(state)` and `codeState()`: the code state of the spec and the internal state of the real object, as one small type.
      - `checkQueries(state)`, `checkRejected(state)` and `comparable(state)`: hooks. By default, the first two do nothing, and `comparable` is true.
   6. **Failure report.** Each failure gives the trace file, the state index, the action, its arguments, and the difference field by field.
   7. **Receipts.** At the end of each successfully replayed trace, write one file under `QUINT_RECEIPTS`, using the actual trace's path relative to `QUINT_REPLAY_ROOT`. Use the file the driver opened to derive the ID and reject files outside that root. Omit receipts when running a test outside the wrapper. A test runner that reports assertion failures without throwing must still exit unsuccessfully for a failed replay. The wrapper compares receipts only when the runner succeeds.

   The core is done when each driver has no loop, no decoder and no file access of its own.
3. Write a driver for each new component, in its own replay suite. When replay suites exist, give the new suites names of the same form, so that the build task finds them. Each driver has these parts:
   1. An action type with one case for each action of the spec. The fields of a case are the arguments that the action picks. The compiler then checks that `step` handles each action.
   2. `init`: create the real object from state 0. Read the constants from `params`, not from a copy in the test.
   3. `step`: call the operation that the action names, with its arguments. For a spec with split steps, call the method at the action that starts the call, and return its result at the action that ends the call.
   4. `expected`: the result that the spec records: the last entry of a call history, or the `impl` field of `lastCall`.
   5. `specState` and `codeState`: convert the code state of the spec and the internal state of the object into the same small type, so that a failure shows the difference field by field. For a spec with split steps, `comparable` is false in the states where a call is in progress.
   6. `checkQueries`: compare every public query with the abstract model. A query is a public method that returns a value and changes no state, such as `size`, `isEmpty`, `get`, `contains`, `keySet` or `iterator`. Call each query with every argument in the value sets in `params`, and with one argument outside them.
   7. `checkRejected`: call each rejected operation in the states where the spec disables it, for example an enqueue when the spec is full. Check that the call returns the failure value or throws the expected exception, and that the internal state does not change.
   8. For an immutable component, keep the real objects in a list with the same indices as `versions` in the spec. `step` calls each operation on the version that the pick `i` names, and `codeState` gives every version. A change to an old version through a shared array or node then fails the test.
4. Read private state through reflection, or from a test in the same module, so that the production code stays as it is. If the language allows neither, ask the user.
5. Run the replays:
   1. Run the replay test command through `bash quint/verify-replay.sh MANIFEST TEST_COMMAND [ARGS...]`. It starts with fresh receipts and compares them with the manifest after all tests pass. Use it for the full check as well as for filtered or live replay tasks. When a replay fails, find out whether the spec or the code is wrong before you change either.
   2. Do three live runs with new seeds. Generate with `SEED` and an isolated `OUT`, then run the same drivers with `QUINT_TRACES` pointing at that output. Print the seed and the command that repeats it. Live generation can set `CHECK_REPLAY_COVERAGE=0` because the fixed corpus already gates coverage. Keep all replay assertions and required scenario checks active. Record each seed and its result.
6. Test the replay with mutations. For each critical rule:
   1. Name the production entry point the driver calls, and list the dependency or scheduler behaviour supplied by the harness. A fake can provide a timer event or input; any production guard or state change it implements is outside the replay's coverage.
   2. Put a small fault in that production rule, such as removing the stale-generation check. Run the unit tests and the replay suite. For a critical mapped observation, show that the named scenario catches the fault at a production assertion. Record the failing test and the assertion that caught it, then revert the mutation. A failing build or an unrelated assertion does not establish replay coverage.
   3. If the mutation survives because the harness substitutes the rule, use a focused test through the real boundary. If that is impractical, mark the rule as model-only, with its reason. Avoid adding production APIs solely for testing.

   Report the rule, production entry point, substitutions, mutation, and which test caught it.

## ITF format

A trace file is a JSON object. Its `vars` field lists the names of the spec variables, and its `states` field is a list of states. Each state is a JSON object with one entry for each spec variable, and with these entries:

| Entry | Meaning |
| --- | --- |
| `#meta` | The state index. |
| `mbt::actionTaken` | The name of the action that made the state. State 0 has `init`. |
| `mbt::nondetPicks` | A record with one entry for each `nondet` binding: `Some` with the picked value, or `None`. A pick that the action does not use still appears. Ignore it. |

`quint test` writes the same format, but its states have no `mbt::actionTaken` and no `mbt::nondetPicks`. The replay of a scenario trace reads each action from the `lastCall` variable. For an action that `.fail()` expects to be disabled, `quint test` writes a state with no variables, only `#meta`.

When the run uses an instance module, the name of a variable starts with the module path, for example `QueueCap3::Queue::ring`. Without an instance module, the name has no path, for example `ring`. Find a variable by its full name, or by the end of its name (`::ring`).

Each Quint value has a fixed JSON shape:

| Quint value | JSON |
| --- | --- |
| `int` | `{"#bigint": "7"}`. The number is a string, so integers of any size fit. |
| `str`, `bool` | A JSON string, a JSON boolean. |
| List | A JSON array. |
| Record | A JSON object. |
| Sum type | `{"tag": "Full", "value": ...}`. A case with no value has `"value": {"#tup": []}`. |
| Tuple | `{"#tup": [...]}` |
| Set | `{"#set": [...]}` |
| Map | `{"#map": [[key, value], ...]}` |

A derived decoder maps a Quint sum type to a type with one case for each variant, by the name in `tag`. It reads the value in this order:

1. A case with no fields ignores the value, such as `{"#tup": []}`.
2. When the value is a record that has every field of the case, the case reads its fields by name, and ignores the other fields of the record. `PushAction({ a: int })` reads this way, and so does an action case `RemoveAction(k)` that gets the picks `{ k, v }`.
3. Otherwise, a case with one field reads the whole value. `Full(int)` reads this way.

A case with several fields that does not match rule 2 fails. The Quint `Option` type maps to the option type of the language. In Rust, `#[serde(tag = "tag", content = "value")]` gives this shape, and the `itf` crate decodes the other encodings. In Scala, write the derivation once with `scala.deriving.Mirror`, because circe derives a different shape for sum types.

State 1 of a trace from a queue spec with capacity 3:

```json
{
  "#meta": { "index": 1 },
  "mbt::actionTaken": "enqueue",
  "mbt::nondetPicks": { "a": { "tag": "Some", "value": { "#bigint": "3" } } },
  "QueueCap3::Queue::enqueued": [ { "#bigint": "3" } ],
  "QueueCap3::Queue::dequeued": [],
  "QueueCap3::Queue::ring": {
    "front": { "#bigint": "0" },
    "rear": { "#bigint": "1" },
    "size": { "#bigint": "1" },
    "slots": [
      { "tag": "Full", "value": { "#bigint": "3" } },
      { "tag": "Empty", "value": { "#tup": [] } },
      { "tag": "Empty", "value": { "#tup": [] } }
    ]
  }
}
```

To match this state, the real queue accepts `enqueue(3)`. After the call, it has `front` 0, `rear` 1, `size` 1, and the slots `3`, empty, empty.
