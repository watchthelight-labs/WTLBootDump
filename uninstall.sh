#!/bin/bash
# <wtl> project: bootdump | file: uninstall.sh | author: watchthelight </wtl>
# Remove the boot dump daemon: sudo ./uninstall.sh. The dumps themselves stay (and bootdump.out, when install put it in the output folder); delete the output folder by hand.
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
ROOTDIR=${GUARD_ROOT:-}   # tests only: a folder that stands in for /
launchctl bootout system/org.watchthelight.bootdump 2>/dev/null
rm -f "$ROOTDIR/Library/LaunchDaemons/org.watchthelight.bootdump.plist" "$ROOTDIR/var/log/bootdump.out"
rm -rf "$ROOTDIR/Library/Application Support/bootdump"
echo "removed; the dumps are still in the output folder (default /Users/Shared/bootdump), with the daemon log bootdump.out if install put it there"
