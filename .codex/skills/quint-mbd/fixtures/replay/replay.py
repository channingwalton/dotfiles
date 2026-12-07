"""Replay every expected file on a latch with a close operation."""

import json
import os
import sys
from pathlib import Path


class Hatch:
    def __init__(self):
        self.closed = False
        self.accepted = 0

    def wait_open(self, accepted):
        if accepted:
            self.accepted += 1

    def close(self):
        self.closed = os.environ.get("MUTATE_CLOSE") != "1"


def state_value(state, name):
    return next(value for key, value in state.items() if key.split("::")[-1] == name)


def replay(path):
    states = json.loads(path.read_text())["states"]
    assert len(states) > 1, f"{path.name}: no calls to replay"
    hatch = Hatch()
    for index, state in enumerate(states):
        if index:
            call = state.get("mbt::actionTaken")
            if call is None:
                call = state_value(state, "lastCall")["tag"]
                call = call[0].lower() + call[1:]
            if call == "close":
                hatch.close()
            elif call == "waitOpen":
                hatch.wait_open(state_value(state, "lastCall")["value"])
            else:
                assert call == "idleClosed", f"{path.name}: unknown action {call}"
        assert hatch.closed == state_value(state, "closed"), f"{path.name}: close disagrees at state {index}"
        assert hatch.accepted == int(state_value(state, "accepted")["#bigint"]), f"{path.name}: counts disagree"


root = Path(sys.argv[1])
selected = sorted(root.glob(sys.argv[2]))
receipt_root = Path(os.environ["QUINT_RECEIPTS"])
manifest_root = Path(os.environ["QUINT_REPLAY_ROOT"])
for path in selected:
    replay(path)
    receipt = receipt_root / path.resolve().relative_to(manifest_root)
    receipt.parent.mkdir(parents=True, exist_ok=True)
    receipt.touch()
print(f"Replayed {len(selected)} traces")
