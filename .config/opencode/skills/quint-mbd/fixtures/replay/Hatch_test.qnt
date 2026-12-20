module Hatch_test {
  import Hatch(CLOSE_IN_STEP = true, IDLE_AFTER_CLOSE = true).* from "./Hatch"
  run closesTest = init.then(close).expect(reachedClosed)
  // quint-mbd: witness Hatch_test
}
