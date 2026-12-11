# Quint spec patterns

The parts and the conventions of a spec, for both workflows. When specs exist, follow their conventions too, such as the names of the instances and the shape of `params`.

## The parts of a spec

Write `quint/<Component>.qnt` and `quint/<Component>_test.qnt`. Each spec has these parts:

- A header comment that names the source file, says what the spec models, and says what it leaves out. Write it as a `/** ... */` block before the module, and give each definition a `///` comment: the report reads only these two forms.
- `const` values for sizes and value sets, and an instance module that gives them small values.
- State variables that mirror the fields of the code, and state variables for the abstract model: a simpler value, such as a list, a map, a set or the history of calls.
- When the spec is replayed, a `params` variable, as [Constants for the replay](#constants-for-the-replay) shows.
- When the replay reads the scenario traces of the spec, a `lastCall` variable, as [The last call](#the-last-call) shows.
- For each operation, a `pure def` guard (`canX`) and a `pure def` update (`applyX`). For each query, a `pure def` that follows the code of the query.
- For each operation, an action that changes the code state and the abstract model together. The `step` action picks an operation and its arguments with `nondet`, in an `any { ... }` expression, so that `mbt::actionTaken` names the leaf action.
- `invariant` definitions (`invariant fifo: bool = ...`) of two kinds:
  - Representation invariants: the fields agree with each other.
  - Refinement invariants: the code state, read through an abstraction function, equals the abstract model. Each return value equals the value that the abstract model gives.
- `observation` definitions (`observation reachedFull: bool = ...`) for the branches and the edge states:
  - one for each branch of each operation: each `if` branch, each `match` case, and each loop that runs no times or several times,
  - one for each edge state of each field: for example full, empty, the wrap of each index (each one separately), collision, and each resize up to the largest one that the instance can reach.

  Make each observation false in state 0. Declare an observation that only one instance can reach, such as an overflow that needs a small bound, in the module of that instance. For a branch observation, use [Branch observations and weighted sampling](#branch-observations-and-weighted-sampling).
- For a model that ends, an idle action that its terminal state guards and that keeps every variable, so that every trace has the full length. The replay calls nothing for it, and still compares the state.
- Scenario tests (`run` definitions) that follow the existing unit tests of the component, as [Scenario tests](#scenario-tests) shows.

Put a module that several specs share in a subfolder, such as `quint/lib/`, and import it with a relative path. The check script and the report read only the top level of `quint/`, and treat each file there as a spec.

A built-in name, such as `size`, `length`, `append`, `put`, `tail` or `item`, cannot be a definition name (error QNT101). Add a prefix.

## Default decisions

- **Concurrency.** Split each method into its statements, with one action for each statement and a program counter for each thread, so that the steps of threads interleave. Model the lock as a variable: the first action of a method takes it and makes the check at the top of the method, and the last action releases it. A call that fails that check is a disabled first action, as **Failed calls** says. Add a `const USE_LOCK: bool`, and make three instances:
  - one with the lock,
  - one without the lock, which must give a counterexample. Show its race also as a fixed `run` test, in a second test module that imports the spec with `USE_LOCK = false`,
  - one with the lock and one thread, for the trace replay.

  The fields agree only when no call is in progress, so guard the invariants that compare them with a `quiescent` value. Give each call a new value, so that a lost or duplicated value shows.
- **Recursive types.** Quint has no recursive types and no recursion (error QNT099), so use value semantics. A linked list is a Quint `List`. A tree is a map from a path (`List[Dir]`, with `type Dir = L | R`) to a node, and the root is `List()`. A recursion down one path is a bounded `fold` over `range(0, t.keys().size() + 1)`: one more step than the number of nodes that the tree has. A recursion over the whole tree visits the deepest level first, so that the results of the children exist before their parent needs them. Check each traversal against an independent definition, such as an order on the paths, not against a second copy of the same fold.
- **Immutable components.** Value semantics cannot show a shared array or node. Keep every version that a client holds in a `versions` list, and the abstract value of each version in a second list with the same indices. Let `step` pick the version for each operation with `nondet`. In the spec, an old version never changes, so the invariants check the newest version. The replay checks that each operation leaves the old versions of the real objects unchanged. Add an observation for an operation on a version that is not the newest.
- **Loops and queries.** Model each method from its code, the queries too. A loop is a bounded `fold` that repeats the loop body, with one more iteration than the loop needs for the current state (`range(0, l.length() + 1)` for a loop over a list), so that a loop that does not end gives a wrong result. For an early `return`, carry a `done` flag in the accumulator. A query that uses a Quint built-in in place of the loop of the code checks the built-in, not the code.
- **Failed calls.** When an operation fails without a change of state, such as a pop from an empty stack, its action is disabled in that state. A scenario test checks that the action is disabled, and the replay checks that the real call fails.
- **Numbers.** All values are `int`. A float constant is a fraction of two `int` constants.

## Branch observations and weighted sampling

Name the event that the action caused, and record it from the pre-state in a sticky flag that starts at `false`. For a queue, `endReleasedWaiter` becomes true when `end` resolves a waiter that was already pending. Check both orders in scenarios: after `next(); end()` the observation holds, and after `end(); next()` it stays false, although `next` returned `Done`.

For a weighted outcome, sample distinct integers: `nondet roll = 1.to(8).oneOf()` with `roll <= 7` succeeds on seven picks out of eight. `Set(true, true, false)` contains two elements, and Quint samples them equally. Record the effective outcome in the action payload when the driver needs it, or read `roll` from the trace when the replay reads the random action. Check the new distribution with the pinned Quint version before you change trace bounds.

## The last call

Record the most recent call in a `lastCall` variable in two cases:

- The call history does not record a return value. Keep the result from the code state as `impl` and the result from the abstract model as `spec`, and compare them in an invariant. The replay reads `impl` as the value that the real call must return.
- The replay reads the scenario traces of the spec. `quint test` records no actions, so the replay reads each action and its arguments from `lastCall`. Every action sets it, and so does each helper action in the test file.

Name each variant after its action, with an upper-case first letter. Give its record one field for each argument, with the name of the `nondet` binding that picks it. `init` sets `NoCall`.

```quint
type Option[a] = Some(a) | None
type Call =
  | NoCall
  | PutAction({ k: int, v: int, impl: Option[int], spec: Option[int] })
  | RemoveAction({ k: int, impl: Option[int], spec: Option[int] })

var lastCall: Call

action putAction(k: int, v: int): bool = {
  val r = implPut(table, k, v)
  all {
    table' = r.table,
    model' = model.put(k, v),
    lastCall' = PutAction({ k: k, v: v, impl: r.old, spec: specGet(model, k) }),
  }
}
```

A new `lastCall` variable adds no `nondet` choice, so the random traces keep their actions and their other variables.

## Constants for the replay

A trace holds the state variables but not the constants. When the replay needs a constant, such as a value set to query, keep it in a `params` variable: a record that `init` sets from the constants, and that every action keeps. The replay reads the constants from `params` in state 0, so a change to the instance reaches the replay without a change to the test.

## Scenario tests

A test file imports the spec with the same constants as an instance. Give each scenario a name that ends in `Test`: `quint test` runs only those. A helper action can start from a fixed state when `init` picks one at random. Write each assertion with `.expect(...)`: an assertion that is an `all { }` step adds a state, and the replay reads that state as a call. A failed call is a disabled action, so test it with `.then(enqueue(1).fail())`, after the `.expect(...)` calls.
