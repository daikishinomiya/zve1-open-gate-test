#!/bin/bash
# ZV-E1 (firmware 2.02) set to PAL: put back what zve1_pal_apply applied (the hot-pixel fix first, then the screen steps and the PAL
# state), in one USB connection. Preview at 3:2 (press C2), camera in stills mode. A cold boot (battery out for 10 seconds) does the same.
cd "$(dirname "$0")" || exit 1
exec "$PWD/run.sh" apply putbackpal25 --active --ddx "$@"
