#!/usr/bin/env bash
# miss-chance.sh SAMPLES TRACES reads lines `NAME COUNT` on its input: how
# many traces of a run of SAMPLES traces reached each observation. It prints
# one line: the chance that TRACES new traces miss one of the observations,
# and the smallest number of traces that meets MISS_CHANCE in settings.sh
# ("N traces meet it", which generate-traces.sh reads). It exits with 1 when
# TRACES does not meet MISS_CHANCE.
#
# The rate of each observation is the lower end of its 95% Wilson interval,
# so a rate from few traces asks for more traces. The chance is the sum of
# the chances of the observations: an upper bound.
set -euo pipefail
# shellcheck source=settings.sh
source "$(dirname "$0")/settings.sh"

awk -v samples="$1" -v traces="$2" -v limit="$MISS_CHANCE" '
  function low(c,   p, z2) {
    p = c / samples
    z2 = 1.96 * 1.96
    return (p + z2 / (2 * samples) - sqrt(z2) * sqrt(p * (1 - p) / samples + z2 / (4 * samples * samples))) / (1 + z2 / samples)
  }
  function chance(n,   i, s) {
    s = 0
    for (i = 1; i <= m; i++) {
      if (rate[i] <= 0) return 1
      if (rate[i] < 1) s += exp(n * log(1 - rate[i]))
    }
    return s < 1 ? s : 1
  }
  function percent(x) { return x >= 0.995 ? "100%" : sprintf("%.2g%%", 100 * x) }
  NF == 2 {
    m++
    name[m] = $1
    count[m] = $2
    rate[m] = low($2)
    if (m == 1 || $2 < count[rarest]) rarest = m
  }
  END {
    if (m == 0) {
      print traces " traces: no observation to reach"
      exit 0
    }
    c = chance(traces)
    if (rate[rarest] <= 0) {
      needed = "no number of traces meets it"
    } else {
      hi = 1
      while (chance(hi) > limit) hi *= 2
      lo = int(hi / 2)
      while (hi - lo > 1) {
        mid = int((lo + hi) / 2)
        if (chance(mid) > limit) lo = mid; else hi = mid
      }
      needed = hi " traces meet it"
    }
    printf "%d traces: miss chance %s (limit %s), %s; rarest %s, in %d of %d traces\n",
      traces, percent(c), percent(limit), needed, name[rarest], count[rarest], samples
    exit c > limit
  }
'
