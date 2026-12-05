#!/bin/bash
# ZV-E1 (firmware 2.02) set to PAL, everything in ONE USB connection: the 4224x2816 state (the sensor pixel for pixel, 4K 25p at
# 300 Mbps, all SteadyShot settings; open_gate_apply_4224x2816_pal25_300mbps), the screen at 3:2 with the C2 preview cycle, and the
# open-gate dead/hot-pixel fix (--ddx: b15, a16, b16; issue 30).
# The read-only check comes first and also reads the camera's system: on a camera set to NTSC it stops before any write. If a step stops,
# the steps written before it are put back in the same connection.
# WRITES into the camera's memory (not firmware, not settings). A cold boot (battery out for 10 seconds) returns it to stock. Put back
# with zve1_pal_fullsensor_putback. Record only XAVC S 4K at 25p, on a V60 / V90 card; never 50p, never XAVC S-I, no HD or S&Q.
# Do NOT play these clips back on the camera (it refuses them, and a second try hung one camera): copy them to a computer.
# The 4224x2816 state has recorded clean on PAL ZV-E1s (takes up to 4 minutes). The hot-pixel fix has run on a camera at 3840x2560 only;
# at this size it is emulated. This combination in one connection has not run on a camera.
cd "$(dirname "$0")" || exit 1
exec "$PWD/run.sh" apply apply4224pal25 --rate300 --ddx "$@"
