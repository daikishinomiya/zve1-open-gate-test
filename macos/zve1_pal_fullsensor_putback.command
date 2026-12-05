#!/bin/bash
# ZV-E1 (firmware 2.02) set to PAL: put back what zve1_pal_fullsensor_apply applied, in one USB connection. Preview at 3:2 (press C2),
# camera in stills mode. A cold boot (battery out for 10 seconds) does the same.
cd "$(dirname "$0")" || exit 1
exec "$PWD/run.sh" apply putback4224pal25 --rate300 --ddx "$@"
