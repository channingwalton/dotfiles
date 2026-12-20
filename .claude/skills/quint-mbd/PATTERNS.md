# Quint spec patterns

The parts and the conventions of a spec, for both workflows. When specs exist, follow their conventions too, such as the names of the instances and the shape of `params`.

## The parts of a spec

For experiments use only the parts needed to answer the question. For maintained specs write `quint/<Rule>.qnt` and `quint/<Rule>_test.qnt`.

- Name the requirement, actors, assumptions, bounds and omissions in a `/** ... */` header. Use `///` definition comments for the report.
- Give constants small values that retain conflicting choices and distinct identities. Keep only state that affects permitted outcomes or lets an independent observer detect a violation. Explain what information is discarded.
- Use the property to choose the abstraction. Two states that look identical now may react differently to the same next event. Preserve that distinction if it can affect the claim. Include independent state for other actors even when the code has no field for it.
- When the spec is replayed, a `params` variable, as [Constants for the replay](#constants-for-the-replay) shows.
- When the replay reads the scenario traces of the spec, a `lastCall` variable, as [The last call](#the-last-call) shows.
- Define guards, transitions and query results from the contract. Let `step` choose actions and inputs nondeterministically. For replay, use `any { ... }` and `nondet` so the driver can identify the choice. Link each free choice to its owner and independent evidence.
- Write invariants from the requirement. Add temporal properties for eventual outcomes and state the fairness assumptions. Keep assumptions separate from conclusions.
- Use `observation` for significant preconditions, orders, failures and boundary states. A reached observation alone establishes no invariant. Do not use a `val` witness with `--witnesses` in place of an observation: `check.sh` counts only `observation` definitions.
- For a data structure whose representation is itself under test, mirror relevant fields and compare to an independent abstract value. Check representation and refinement invariants. Only in that case consider observations per internal branch or field edge, such as wraparound.

  Make each observation false in state 0. Declare an observation that only one instance can reach, such as an overflow that needs a small bound, in the module of that instance. For a branch observation, use [Branch observations and weighted sampling](#branch-observations-and-weighted-sampling).
- For fixed-length replay of a terminating process, an idle action may preserve the terminal state. Check for unintended deadlock first. Reassess stuttering and fairness before using this instance for progress.
- Derive [scenario tests](#scenario-tests) from requirement examples and hypothesised failures.

Put a module that several specs share in a subfolder, such as `quint/lib/`, and import it with a relative path. The check script and the report read only the top level of `quint/`, and treat each file there as a spec.

A built-in name, such as `size`, `length`, `append`, `put`, `tail` or `item`, cannot be a definition name (error QNT101). Add a prefix.

## Default decisions

- **Concurrency.** Split actions where interleaving, waiting or failure can change observable behaviour. Document why grouped steps are atomic for this property. When checking a lock implementation, use per-thread program counters and statement-level steps as needed. Try a second instance without the lock and check the predicted race. A serial replay cannot establish concurrent behaviour.
- **Recursive types.** Quint has no recursive types and no recursion (error QNT099), so use value semantics. A linked list is a Quint `List`. A tree is a map from a path (`List[Dir]`, with `type Dir = L | R`) to a node, and the root is `List()`. A recursion down one path is a bounded `fold` over `range(0, t.keys().size() + 1)`: one more step than the number of nodes that the tree has. A recursion over the whole tree visits the deepest level first, so that the results of the children exist before their parent needs them. Check each traversal against an independent definition, such as an order on the paths, not against a second copy of the same fold.
- **Immutable components.** Value semantics cannot show a shared array or node. Keep every version that a client holds in a `versions` list, and the abstract value of each version in a second list with the same indices. Let `step` pick the version for each operation with `nondet`. In the spec, an old version never changes, so the invariants check the newest version. The replay checks that each operation leaves the old versions of the real objects unchanged. Add an observation for an operation on a version that is not the newest.
- **Loops and queries.** Specify the observable result independently. Model internal iterations only when the property concerns the algorithm itself.
- **Failed calls.** For a disabled operation that the interface must reject without effect, test the rejected call. If a failure changes state or the choice of error matters, model its outcome explicitly.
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

A test file imports the spec with the same constants as an instance. Give each scenario a name that ends in `Test`: `quint test` runs only those. A helper action can start from a fixed state when `init` picks one at random. Write each assertion with `.expect(...)`: an assertion that is an `all { }` step adds a state, and the replay reads that state as a call. For a disabled action use `.then(enqueue(1).fail())` after the `.expect(...)` calls. For an enabled failure transition assert its error and effects.
