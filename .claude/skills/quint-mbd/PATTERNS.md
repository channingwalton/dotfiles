# Quint spec patterns

The parts and the shapes of a spec in Quint, for phase 2 of SETUP.md and stage 2 of SPEC-TO-CODE.md. Copy the shape, not the names. The examples model a circular queue, a buffer with a lock, a binary search tree and an immutable vector.

Read the sections up to [Scenario tests](#scenario-tests) before you write the first spec. Read each later section only for a component that has its feature: concurrency, a recursive type or immutable versions.

## The parts of a spec

Write `quint/<Component>.qnt` and `quint/<Component>_test.qnt`. When specs exist, follow their conventions too, such as the names of the instances and the shape of `params`. Each spec has these parts:

- A header comment that names the source file, says what the spec models, and says what it leaves out.
- `const` values for sizes and value sets, and an instance module that gives them small values.
- State variables that mirror the fields of the code, and state variables for the abstract model.
- When the spec is replayed, a `params` variable, as [Constants for the replay](#constants-for-the-replay) shows.
- When the replay reads the scenario traces of the spec, a `lastCall` variable, as [The last call](#the-last-call) shows.
- For each operation, a `pure def` guard (`canX`) and a `pure def` update (`applyX`). For each query, a `pure def` that follows the code of the query.
- For each operation, an action that changes the code state and the abstract model together. The `step` action picks an operation and its arguments with `nondet`, in an `any { ... }` expression, so that `mbt::actionTaken` names the leaf action.
- `invariant` definitions of two kinds:
  - Representation invariants: the fields agree with each other.
  - Refinement invariants: the code state, read through an abstraction function, equals the abstract model. Each return value equals the value that the abstract model gives.
- `observation` definitions for the branches and the edge states:
  - one for each branch of each operation: each `if` branch, each `match` case, and each loop that runs no times or several times,
  - one for each edge state of each field: for example full, empty, the wrap of each index (each one separately), collision, and each resize up to the largest one that the instance can reach.

  Make each observation false in state 0. Declare an observation that only one instance can reach, such as an overflow that needs a small bound, in the module of that instance. For a branch observation, use [Branch observations and weighted sampling](#branch-observations-and-weighted-sampling).
- For a model that ends, an idle action that its terminal state guards and that keeps every variable, so that every trace has the full length. The replay calls nothing for it, and still compares the state.
- Scenario tests (`run` definitions) that follow the existing unit tests of the component, as [Scenario tests](#scenario-tests) shows.

Put a module that several specs share in a subfolder, such as `quint/lib/`, and import it with a relative path. The check script and the report read only the top level of `quint/`, and treat each file there as a spec.

Use `observation` definitions in place of the `--witnesses` checks of the quint:quint-modeling skill: the check scripts read the counts that `quint run` gives for them.

A built-in name, such as `size`, `length`, `append`, `put`, `tail` or `item`, cannot be a definition name (error QNT101). Add a prefix.

## A spec with refinement invariants

Every spec has this shape. The code state mirrors the fields of the code, and the abstract model is a simpler value (here, the call history). Each action changes both. The invariants compare them.

```quint
// -*- mode: Bluespec; -*-
/**
 * Circular queue with a fixed capacity.
 *
 * Source: src/main/scala/Queue.scala
 *
 * The state mirrors the fields of the code: the slot array, `front`, `rear`
 * and `size`. The abstract model is the call history. Left out: the failed
 * calls (their actions are disabled) and generic element types.
 */
module Queue {
  const CAP: int
  const VALUES: Set[int]

  type Slot = Empty | Full(int)
  type Ring = { slots: List[Slot], front: int, rear: int, size: int }

  /// The code state.
  var ring: Ring
  /// The abstract model: the values that enqueue accepted, and the values that dequeue returned.
  var enqueued: List[int]
  var dequeued: List[int]

  pure def canEnqueue(r: Ring): bool = r.size < r.slots.length()

  pure def applyEnqueue(r: Ring, a: int): Ring = {
    ...r,
    slots: r.slots.replaceAt(r.rear, Full(a)),
    rear: (r.rear + 1) % r.slots.length(),
    size: r.size + 1,
  }

  pure def canDequeue(r: Ring): bool = r.size > 0

  pure def applyDequeue(r: Ring): Ring = {
    ...r,
    slots: r.slots.replaceAt(r.front, Empty),
    front: (r.front + 1) % r.slots.length(),
    size: r.size - 1,
  }

  pure def valueOf(s: Slot): int =
    match s {
      | Full(a) => a
      | Empty => -1 // no client value is -1, so a refinement invariant fails
    }

  /// The abstraction function: the values in the ring, oldest first.
  pure def contents(r: Ring): List[int] =
    range(0, r.size).foldl(List(), (acc, i) => acc.append(valueOf(r.slots[(r.front + i) % r.slots.length()])))

  action init = all {
    ring' = { slots: range(0, CAP).foldl(List(), (acc, _) => acc.append(Empty)), front: 0, rear: 0, size: 0 },
    enqueued' = List(),
    dequeued' = List(),
  }

  action enqueue(a: int): bool = all {
    canEnqueue(ring),
    ring' = applyEnqueue(ring, a),
    enqueued' = enqueued.append(a),
    dequeued' = dequeued,
  }

  action dequeue: bool = all {
    canDequeue(ring),
    ring' = applyDequeue(ring),
    enqueued' = enqueued,
    dequeued' = dequeued.append(valueOf(ring.slots[ring.front])),
  }

  action step = {
    nondet a = VALUES.oneOf()
    any { enqueue(a), dequeue }
  }

  /// Representation invariant: the fields agree with each other.
  invariant ringConsistent: bool = and {
    0 <= ring.size and ring.size <= CAP,
    ring.rear == (ring.front + ring.size) % CAP,
    ring.slots.indices().forall(p => (ring.slots[p] != Empty) iff ((p - ring.front + CAP) % CAP < ring.size)),
  }

  /// Refinement invariant: values leave in the order that they arrived, and
  /// the ring holds the rest. `dequeued` records each return value of
  /// dequeue, so this also checks the return values.
  invariant fifo: bool = and {
    dequeued == enqueued.slice(0, dequeued.length()),
    contents(ring) == enqueued.slice(dequeued.length(), enqueued.length()),
  }

  observation reachedFull: bool = ring.size == CAP
  observation drainedAfterUse: bool = ring.size == 0 and dequeued.length() > 0
  observation rearWrapped: bool = enqueued.length() > CAP
  observation frontWrapped: bool = dequeued.length() > CAP
}

module QueueCap3 {
  import Queue(CAP = 3, VALUES = Set(1, 2, 3)).*
}
```

## Branch observations and weighted sampling

Name the event the action caused. For a queue, `endReleasedWaiter` becomes true when `end` resolves a waiter that was already pending. Record that fact in `end` from the pre-state, for example by setting a sticky flag when `pending` is non-empty. Start the flag at `false`. Check both sequences in scenarios:

| Calls | Observation |
| --- | --- |
| `next(); end()` | `endReleasedWaiter` holds |
| `end(); next()` | `endReleasedWaiter` stays false, even though `next` returned `Done` |

For a weighted outcome, sample distinct integers. For example, make an operation succeed on seven picks out of eight:

```quint
nondet roll = 1.to(8).oneOf()
finish(roll <= 7)
```

`Set(true, true, false)` contains two elements and samples them equally. Record the effective outcome in the action payload when the driver needs it, or read `roll` from the trace when replaying the random action. Check the new distribution with the pinned Quint version before changing trace bounds.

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

action step = {
  nondet k = KEYS.oneOf()
  nondet v = VALUES.oneOf()
  any { putAction(k, v), removeAction(k) }
}

invariant resultsAgree: bool =
  match lastCall {
    | NoCall => true
    | PutAction(c) => c.impl == c.spec
    | RemoveAction(c) => c.impl == c.spec
  }
```

A new `lastCall` variable adds no `nondet` choice, so the random traces keep their actions and their other variables.

## Constants for the replay

A trace holds the state variables but not the constants. When the replay needs a constant, such as a value set to query, keep it in a `params` variable. `init` sets it from the constants, and every action keeps it. The replay reads the constants from `params` in state 0, so a change to the instance reaches the replay without a change to the test.

```quint
const KEYS: Set[int]
const OTHER_KEY: int

/// The constants that the replay needs. `init` sets it, and no action changes it.
var params: { keys: Set[int], otherKey: int }

action init = all {
  params' = { keys: KEYS, otherKey: OTHER_KEY },
  model' = Map(),
}

action putAction(k: int, v: int): bool = all {
  params' = params,
  model' = model.put(k, v),
}
```

## A loop

Model each loop of the code as a bounded fold that repeats the loop body. This includes the loops of the queries. Give the fold one more iteration than the loop needs, so that a loop that does not end gives a wrong result. For an early `return`, carry a `done` flag in the accumulator.

```quint
/// var acc = z; var current = this
/// while (current ne Nil) { acc = f(acc, current.head); current = current.tail }
pure def foldLeftLoop(l: List[a], z: b, f: (b, a) => b): b =
  range(0, l.length() + 1).foldl({ acc: z, current: l }, (s, _) =>
    if (s.current == List()) s
    else { acc: f(s.acc, s.current[0]), current: s.current.slice(1, s.current.length()) }
  ).acc
```

## Scenario tests

A test file imports the spec with the same constants as an instance. A helper action can start from a fixed state when `init` picks one at random. Write each assertion with `.expect(...)`: an assertion that is an `all { }` step adds a state, and the replay reads that state as a call. A failed call is a disabled action, so test it with `.fail()`. Put `.fail()` after the `.expect(...)` calls.

```quint
// -*- mode: Bluespec; -*-
/// Scenario tests for Queue.qnt. They follow the unit tests of the queue.
module Queue_test {
  import Queue(CAP = 3, VALUES = Set(1, 2, 3)).* from "./Queue"

  run wrapAroundTest =
    init
      .then(3.reps(i => enqueue(i + 1)))
      .then(dequeue)
      .then(enqueue(1))
      .expect(ring.front == 1 and ring.rear == 1 and contents(ring) == List(2, 3, 1))

  /// A failed call is a disabled action.
  run cannotEnqueueFullQueueTest =
    init
      .then(3.reps(i => enqueue(i + 1)))
      .expect(ring.size == CAP)
      .then(enqueue(1).fail())
}
```

## Split steps, a lock and `USE_LOCK`

Each statement of a method is one action, so the statements of different threads interleave. A program counter (`pc`) for each thread names the statement that runs next. The first action takes the lock and makes the check at the top of the method. The action of the last statement releases the lock.

```quint
const THREADS: Set[int]
const USE_LOCK: bool

type Lock = Free | HeldBy(int)
/// The statement that the thread runs next.
type Pc = Idle | EnqWrite | EnqAdvance | EnqCount
type ThreadState = { pc: Pc, item: int }

var threads: int -> ThreadState
var lock: Lock
/// The next value to enqueue. Each value is enqueued once, so a lost or duplicated value shows.
var nextItem: int

pure def canAcquire(useLock: bool, l: Lock): bool = not(useLock) or l == Free
pure def acquire(useLock: bool, t: int): Lock = if (useLock) HeldBy(t) else Free

/// `synchronized { if (currentSize == capacity) Left(...) else { ...`
action startEnqueue(t: int): bool = all {
  canAcquire(USE_LOCK, lock),
  threads.get(t).pc == Idle,
  buffer.currentSize != CAPACITY,
  buffer' = buffer,
  threads' = threads.set(t, { pc: EnqWrite, item: nextItem }),
  lock' = acquire(USE_LOCK, t),
  nextItem' = nextItem + 1,
  enqueued' = enqueued,
}

/// `currentSize += 1`, then the end of `synchronized`.
action enqCount(t: int): bool = all {
  threads.get(t).pc == EnqCount,
  buffer' = { ...buffer, currentSize: buffer.currentSize + 1 },
  threads' = threads.set(t, { pc: Idle, item: 0 }),
  lock' = Free,
  nextItem' = nextItem,
  enqueued' = enqueued.append(threads.get(t).item),
}

action step = {
  nondet t = THREADS.oneOf()
  any { startEnqueue(t), enqWrite(t), enqAdvance(t), enqCount(t), startDequeue(t), ... }
}

/// The fields agree only when no call is in progress.
val quiescent: bool = THREADS.forall(t => threads.get(t).pc == Idle)

invariant mutualExclusion: bool =
  USE_LOCK implies THREADS.forall(t => (threads.get(t).pc != Idle) iff (lock == HeldBy(t)))

invariant fifo: bool = quiescent implies ...

module BufferLocked {
  import Buffer(CAPACITY = 2, THREADS = Set(1, 2, 3), USE_LOCK = true).*
}

/// The counterexample: the same code without the lock.
module BufferUnlocked {
  import Buffer(CAPACITY = 2, THREADS = Set(1, 2, 3), USE_LOCK = false).*
}

/// The instance for the trace replay: one thread, so each call ends before the next starts.
module BufferOneThread {
  import Buffer(CAPACITY = 2, THREADS = Set(1), USE_LOCK = true).*
}
```

- One statement is one step. The machine can split a statement such as `size += 1` into a read and a write. That gives more races without the lock, not fewer, so the counterexample stays valid.
- Show the race that the lock prevents as a fixed `run` test, in a second test module that imports the spec with `USE_LOCK = false`.

## A tree as a map from paths

A tree is a map from a path to a node, and the root is `List()`. A recursion down one path is a bounded fold, with one more step than the number of nodes.

```quint
type Dir = L | R
type Path = List[Dir]
type Node = { key: int, value: int }

var bst: Path -> Node

/// Every node except the root has a parent.
invariant isTree: bool =
  bst.keys().forall(p => p == List() or bst.keys().contains(p.slice(0, p.length() - 1)))

/// The path where the recursion of `insert` and `search` stops: the node
/// with key k, or the empty subtree where k belongs.
pure def descend(t: Path -> Node, k: int): Path =
  range(0, t.keys().size() + 1).foldl({ path: List(), done: false }, (s, _) =>
    if (s.done or not(t.keys().contains(s.path))) { ...s, done: true }
    else if (k < t.get(s.path).key) { ...s, path: s.path.append(L) }
    else if (k > t.get(s.path).key) { ...s, path: s.path.append(R) }
    else { ...s, done: true }
  ).path
```

A recursion over the whole tree visits the deepest level first, so the results of the children exist before their parent needs them.

```quint
/// this match { case Leaf(v) => leaf(v); case Branch(v, l, r) => branch(v, l.f, r.f) }
pure def bottomUp(t: Path -> int, leaf: (int) => a, branch: (int, a, a) => a): a = {
  val deepest = t.keys().fold(0, (m, p) => if (p.length() > m) p.length() else m)
  val results = range(0, deepest + 1).foldl(Map(), (done, i) =>
    t.keys().filter(p => p.length() == deepest - i).fold(done, (acc, p) =>
      acc.put(p,
        if (not(t.keys().contains(p.append(L)))) leaf(t.get(p))
        else branch(t.get(p), acc.get(p.append(L)), acc.get(p.append(R))))))
  results.get(List())
}
```

Check each traversal against an independent definition, for example an order on the paths, not against a second copy of the same fold.

## An immutable component

A client can call an operation on any version that it holds, not only on the newest. Keep every version in a list, and let `step` pick the version with `nondet`. In the spec, an old version never changes, so the invariants check the newest version. The replay checks the old versions of the real objects.

```quint
/// Every version that a client holds, in the order of creation.
var versions: List[Vec]
/// The abstract value of each version, with the same indices.
var models: List[List[int]]
/// The index of the version that the most recent operation used.
var lastBase: int

action appendAction(i: int, a: int): bool = all {
  versions' = versions.append(implAppend(versions[i], a)),
  models' = models.append(models[i].append(a)),
  lastBase' = i,
}

action step = {
  nondet i = versions.indices().oneOf()
  nondet a = VALUES.oneOf()
  any { appendAction(i, a), prependAction(i, a) }
}

val newest: Vec = versions[versions.length() - 1]
val newestModel: List[int] = models[models.length() - 1]

invariant abstraction: bool = newest.storage.slice(0, newest.actualSize) == newestModel

/// An operation on a version that was not the newest.
observation usedOldVersion: bool = lastBase < versions.length() - 2
```
