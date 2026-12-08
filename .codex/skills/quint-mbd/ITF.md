# ITF format

The Informal Trace Format (ITF) of the Quint traces, for the decoders of a new replay core (REPLAY.md step 2).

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
