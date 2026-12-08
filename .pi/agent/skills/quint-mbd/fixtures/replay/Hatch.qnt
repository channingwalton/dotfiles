module Hatch {
  const CLOSE_IN_STEP: bool
  const IDLE_AFTER_CLOSE: bool
  type Call = NoCall | WaitOpen(bool) | Close | IdleClosed
  var closed: bool
  var lastCall: Call
  var accepted: int

  action init = all { closed' = false, lastCall' = NoCall, accepted' = 0 }
  action waitOpen(ok: bool): bool = all {
    not(closed), closed' = false, lastCall' = WaitOpen(ok),
    accepted' = accepted + (if (ok) 1 else 0),
  }
  action close = all { not(closed), closed' = true, lastCall' = Close, accepted' = accepted }
  action idleClosed = all { closed, closed' = closed, lastCall' = IdleClosed, accepted' = accepted }
  action step = {
    nondet roll = 1.to(8).oneOf()
    any {
      all { not(CLOSE_IN_STEP), waitOpen(roll <= 7) },
      all { CLOSE_IN_STEP, close },
      all { IDLE_AFTER_CLOSE, idleClosed },
    }
  }
  invariant closedAfterClose: bool = closed iff (lastCall == Close or lastCall == IdleClosed)
  observation reachedClosed: bool = closed
}

module HatchMain { import Hatch(CLOSE_IN_STEP = true, IDLE_AFTER_CLOSE = true).* }
module HatchReplay { import Hatch(CLOSE_IN_STEP = false, IDLE_AFTER_CLOSE = true).* }
module HatchDeadlock { import Hatch(CLOSE_IN_STEP = true, IDLE_AFTER_CLOSE = false).* }
module HatchBroken {
  import Hatch(CLOSE_IN_STEP = true, IDLE_AFTER_CLOSE = true).*
  invariant neverCloses: bool = not(closed)
}
module HatchInitial {
  import Hatch(CLOSE_IN_STEP = true, IDLE_AFTER_CLOSE = true).*
  observation alreadyOpen: bool = not(closed)
}
