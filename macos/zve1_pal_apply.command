#!/bin/bash
# ZV-E1 (firmware 2.02) set to PAL, everything in ONE USB connection: the default PAL state (3840x2560 open gate at 4K 25p, file headers
# 3840x2560, the screen at 3:2 and the C2 preview cycle; open_gate_apply_pal25) with the sensor step that also covers SteadyShot Active
# and Dynamic Active (--active, X5), and the open-gate dead/hot-pixel fix (--ddx: b15, a16, b16; issue 30).
# The read-only check comes first and also reads the camera's system: on a camera set to NTSC it stops before any write. If a step stops,
# the steps written before it are put back in the same connection.
# WRITES into the camera's memory (not firmware, not settings). A cold boot (battery out for 10 seconds) returns it to stock. Put back
# with zve1_pal_putback. Record only XAVC S 4K at 25p; never 50p, never XAVC S-I. APS-C, Proxy and S&Q off; Power Save Start Time Off.
# Each part has run on a PAL ZV-E1; this combination in one connection has not.
cd "$(dirname "$0")" || exit 1
exec "$PWD/run.sh" apply applypal25 --active --ddx "$@"
