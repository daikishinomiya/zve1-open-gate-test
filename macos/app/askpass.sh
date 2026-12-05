#!/bin/sh
# sudo's fallback when Touch ID is off or was cancelled: macOS's own dialog asks for the password and hands it to sudo.
# The app does not read it.
exec /usr/bin/osascript -e 'on run argv' \
  -e 'text returned of (display dialog (item 1 of argv) with title "ZVE1 Open Gate" default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" with icon caution)' \
  -e 'end run' -- "${1:-Password:}"
