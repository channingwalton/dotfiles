# shellcheck shell=bash disable=SC2034 # the scripts that source this file read the values
# The settings of the Quint checks, in one place: check.sh,
# generate-traces.sh, miss-chance.sh and report.mjs read this file. An
# environment variable of the same name overrides a value for one run.

# The miss chance, as a fraction (0.01 is 1%): the highest chance that a new
# draw of random traces misses an observation that the traces must reach. A
# new seed, a change to a spec or a new Quint release draws the traces again,
# and a miss then fails the build for a reason that has nothing to do with
# the change.
MISS_CHANCE=${MISS_CHANCE:-0.01}

# The seed of every Quint run, so that the same specs give the same results.
# A live run sets its own.
SEED=${SEED:-1}

# check.sh: the number and length of the random runs of each simulated
# instance.
SIMULATION_SAMPLES=${SIMULATION_SAMPLES:-10000}
SIMULATION_STEPS=${SIMULATION_STEPS:-30}

# generate-traces.sh: the length of each random trace.
TRACE_STEPS=${TRACE_STEPS:-40}

# generate-traces.sh: the number of random runs of each replay instance that
# measure how often its traces reach each observation. From these rates, the
# script calculates the number of traces that meets the miss chance.
RATE_SAMPLES=${RATE_SAMPLES:-5000}

# generate-traces.sh: the fewest and the most random traces of each replay
# instance. An instance gets the number that meets the miss chance, but not
# fewer than MIN_TRACES. The script fails when that number is more than
# MAX_TRACES, which keeps the replay time in a limit.
MIN_TRACES=${MIN_TRACES:-100}
MAX_TRACES=${MAX_TRACES:-1000}
