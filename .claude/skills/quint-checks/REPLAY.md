# Trace replay

Phase 4 of the quint-checks skill. Record random runs of each spec, replay them on the real code, and compare the code with the spec after each step.

## Steps

1. If `quint/generate-traces.sh` exists, keep its lines, and apply the fixes that the user accepted in phase 1. Otherwise, copy `templates/generate-traces.sh` from this skill to `quint/generate-traces.sh`, and set `OUT` to the test resources folder of the project. Add one `generate` line for each new replayed instance:
   - For a spec with split steps, use the instance with one thread. Each call then ends before the next call starts, so the real code can replay it.
   - The script fails when an observation is reached in none of the written traces. Give that instance more traces or more steps in its `generate` line until the script passes.

   The traces go into the repository with the tests, so the normal test run replays them without Quint.
2. If the test code has a decoder for the Informal Trace Format (ITF), use it, and add only the functions that the new suites need. Otherwise, write one, as [ITF format](#itf-format) describes. Use the JSON library of the project, or add one as a test dependency.
3. Write one replay suite for each new component, with one test for each trace file. When replay suites exist, give the new suites names of the same form, so that the build task finds them. Each test does these steps:
   1. Create the real object from state 0. Read the constants that the test needs from `params` in state 0, not from a copy in the test.
   2. For each later state, call the operation that `mbt::actionTaken` names, with the values from `mbt::nondetPicks`. For a spec with split steps, call the method at the action that starts the call, and compare its return value at the action that ends the call.
   3. Compare the return value with the value that the spec gives: the last entry of a call history, or the `impl` field of the most recent call.
   4. Read the internal state of the object, and compare it with the code state of the spec. Convert both into the same small value type, so that a failure shows the difference field by field. For a spec with split steps, compare only the states where no call is in progress.
   5. Compare every public query with the abstract model. A query is a public method that returns a value and changes no state, such as `size`, `isEmpty`, `get`, `contains`, `keySet` or `iterator`. Call each query with every argument in the value sets in `params`, and with one argument outside them.
   6. Call each rejected operation in the states where the spec disables it, for example an enqueue when the spec is full. Check that the call returns the failure value or throws the expected exception, and that the internal state does not change.
   7. For an immutable component, keep the real objects in a list with the same indices as `versions` in the spec. Call each operation on the version that the pick `i` names. After each step, compare every version with its state in the spec. A change to an old version through a shared array or node then fails the test.
   8. Give each assertion a clue: the trace file, the state index and the action.
4. Read private state through reflection, or from a test in the same module, so that the production code stays as it is. If the language allows neither, ask the user.
5. Run the replay suites. When one fails, find out whether the spec or the code is wrong before you change either.
6. Test the replay with mutations. For each replayed component:
   1. Put one small fault in the code, for example `>` in place of `>=` in a boundary check.
   2. Run the existing unit tests and the replay suite, and record which of them fail.
   3. Revert the mutation.

   Report a table with these columns: mutation, unit tests, replay.

## ITF format

A trace file is a JSON object. Its `states` field is a list of states. Each state is a JSON object with one entry for each spec variable, and with these entries:

| Entry | Meaning |
| --- | --- |
| `#meta` | The state index. |
| `mbt::actionTaken` | The name of the action that made the state. State 0 has `init`. |
| `mbt::nondetPicks` | A record with one entry for each `nondet` binding: `Some` with the picked value, or `None`. A pick that the action does not use still appears. Ignore it. |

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
