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

1. Write the traces. If `quint/generate-traces.sh` exists, keep its lines, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/generate-traces.sh` from this skill to `quint/generate-traces.sh`, and set the default of `OUT` to the test resources folder of the project. Then add these lines:
   - One `generate` line for each new replayed instance. For a spec with split steps, use the instance with one thread. Each call then ends before the next call starts, so the real code can replay it. The script fails when an observation is reached in none of the written traces. Give that instance more traces or more steps in its `generate` line until the script passes.
   - One `scenarios` line for each test module whose scenarios the user chose to replay in phase 1. Its spec needs a `lastCall` variable, as [The last call](PATTERNS.md#the-last-call) shows.

   The traces go into the repository with the tests, so the normal test run replays them without Quint.
2. Build the replay core. If the test code has a replay core, use it, and add only what the new drivers need. If the test code has only an ITF decoder, build the core around it. Otherwise, write the core from these parts. Use the JSON library of the project, or add one as a test dependency.
   1. **Decoders.** Write one decoder for each ITF encoding in [ITF format](#itf-format). Derive the decoders of records and sum types from the names of the fields and the cases, so that a driver declares a type and gets its decoder.
   2. **Lookup.** Find a variable by its full name or by the end of its name (`::ring`), and a value inside it by a path of record fields. A path reaches state that lives inside another variable, as in a spec that uses the Choreo library.
   3. **Actions.** By default, the action of a state is `mbt::actionTaken`, and its arguments are the `Some` entries of `mbt::nondetPicks`. A driver can name an action variable in place of these, such as `lastCall`: the tag gives the action, with a lower-case first letter, and the record in the value gives the arguments. Scenario traces need the action variable. State 0 is always `init`. The core decodes each action into the action type of the driver. An empty or unknown action name fails, with the name and the state index.
   4. **Trace sources.** List the `*.itf.json` files in the trace folder of each driver, sorted by name, and make one test for each file. When the setting `QUINT_TRACES` names a folder, read the trace folders of the drivers from there, in place of the test resources. `QUINT_TRACES` is an environment variable, or a system property when the build tool runs the tests in its own process (sbt without `fork`).
   5. **Replay loop.** For each trace, call `init` with state 0. Then, for each later state, decode the action, call `step`, and compare its result with `expected`. Then call `checkQueries` and `checkRejected`, and compare `specState` with `codeState` when `comparable` is true. Each driver gives these functions:
      - `init(state)`: create the real object, with the constants from `params`.
      - `step(action)`: call the real operation, and return its result.
      - `expected(action, state)`: the result that the spec records for the action, or none.
      - `specState(state)` and `codeState()`: the code state of the spec and the internal state of the real object, as one small type.
      - `checkQueries(state)`, `checkRejected(state)` and `comparable(state)`: hooks. By default, the first two do nothing, and `comparable` is true.
   6. **Failure report.** Each failure gives the trace file, the state index, the action, its arguments, and the difference field by field.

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
   1. Replay the random traces and the scenario traces. When a replay fails, find out whether the spec or the code is wrong before you change either.
   2. Do three live runs, each with a new random seed. For each run, run `quint/generate-traces.sh` with `SEED` set to the seed and `OUT` set to a new temporary folder. Then run the replay suites with `QUINT_TRACES` set to that folder. Record each seed and its result. A failed live run shows a fault that the committed traces miss: find its cause as in step 5.1.
6. Test the replay with mutations. For each replayed component:
   1. Put one small fault in the code, for example `>` in place of `>=` in a boundary check.
   2. Run the existing unit tests and the replay suite, and record which of them fail.
   3. Revert the mutation.

   Report a table with these columns: mutation, unit tests, replay.

## ITF format

A trace file is a JSON object. Its `vars` field lists the names of the spec variables, and its `states` field is a list of states. Each state is a JSON object with one entry for each spec variable, and with these entries:

| Entry | Meaning |
| --- | --- |
| `#meta` | The state index. |
| `mbt::actionTaken` | The name of the action that made the state. State 0 has `init`. |
| `mbt::nondetPicks` | A record with one entry for each `nondet` binding: `Some` with the picked value, or `None`. A pick that the action does not use still appears. Ignore it. |

`quint test` writes the same format, but its states have no `mbt::actionTaken` and no `mbt::nondetPicks`. The replay of a scenario trace reads each action from the `lastCall` variable.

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

A derived decoder maps a Quint sum type to a type with one case for each variant, by the name in `tag`. A case with no fields reads `{"#tup": []}`, a case with one field reads the value, and a case with several fields reads a record by field name. The Quint `Option` type maps to the option type of the language. In Rust, `#[serde(tag = "tag", content = "value")]` gives this shape, and the `itf` crate decodes the other encodings. In Scala, write the derivation once with `scala.deriving.Mirror`, because circe derives a different shape for sum types.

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
