# Trace replay

Phase 4 of the quint-mbt skill. Record random runs of each approved spec, replay them on the real code, and compare the code with the spec after each step.

## Steps

1. Write `quint/generate-traces.sh`. Start it with `set -euo pipefail`, and make it `cd` to its own folder. For each approved component, it does these steps:
   1. Delete the old trace folder in the test resources of the project, and create it again with `mkdir -p`. The delete removes old traces with higher numbers. `quint run` fails if the folder does not exist.
   2. Run this command:
      ```sh
      quint run <Spec>.qnt --main=<Instance> --mbt --seed=1 \
        --max-steps=40 --max-samples=20 --n-traces=20 \
        --out-itf='<folder>/trace_{seq}.itf.json'
      ```
   3. Fail on a non-zero exit, and print the output of `quint run`. Quint checks every `invariant` definition while it writes the traces, so a spec that breaks one gives no traces.
   4. Remove the creation time from each file with `jq -c 'del(."#meta".description, ."#meta".timestamp)'`. With the fixed seed, a file then changes only when the spec changes.

   The traces go into the repository with the tests, so the normal test run replays them without Quint.
2. Write a decoder for the Informal Trace Format (ITF) in the test code, as [ITF format](#itf-format) describes. Use the JSON library of the project, or add one as a test dependency.
3. Write one replay suite for each component, with one test for each trace file. Each test does these steps:
   1. Create the real object from state 0.
   2. For each later state, call the operation that `mbt::actionTaken` names, with the values from `mbt::nondetPicks`.
   3. Compare the return value with the value that the abstract model gives. For example, a dequeue returns the last value of the history of dequeued values in the spec.
   4. Read the internal state of the object, and compare it with the code state of the spec. Convert both into the same small value type, so that a failure shows the difference field by field.
   5. Compare the public queries, such as size, empty, get and contains, with the abstract model.
   6. Give each assertion a clue: the trace file, the state index and the action.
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
