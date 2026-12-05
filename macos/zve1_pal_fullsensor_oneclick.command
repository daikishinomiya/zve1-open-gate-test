#!/bin/bash
# ZV-E1 (firmware 2.02) set to PAL: the same as zve1_pal_fullsensor_apply, without the two typed answers (the firmware version and YES).
# Double-clicking this file IS the confirmation: it WRITES into the camera's memory as soon as the camera is found.
# The read-only check still runs first in the same connection: it compares the camera's own files with the 2.02 update and reads the
# camera's system, and nothing is written unless it says READY. macOS still asks for the password (or Touch ID, if sudo is set up for it).
cd "$(dirname "$0")" || exit 1
exec "$PWD/run.sh" apply apply4224pal25 --rate300 --ddx --firmware-shown 2.02 --yes "$@"
