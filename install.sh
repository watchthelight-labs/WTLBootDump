#!/bin/bash
# <wtl> project: bootdump | file: install.sh | author: watchthelight </wtl>
# Install the boot dump daemon: sudo ./install.sh. It runs once now (dumping the current boot) and at every boot.
# BOOTDUMP_DIR in the environment or in an existing bootdump.conf moves the output folder. Undo: sudo ./uninstall.sh
set -e
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
ROOTDIR=${GUARD_ROOT:-}   # tests only: a folder that stands in for /
LIB="$ROOTDIR/Library/Application Support/bootdump"; PLIST=$ROOTDIR/Library/LaunchDaemons/org.watchthelight.bootdump.plist
[ ! -L "$LIB" ] || { echo "refusing: $LIB is a symbolic link"; exit 1; }
mkdir -p "$LIB"; chown root:wheel "$LIB"; chmod 755 "$LIB"
# the output folder named in an existing config (read as text: a root install script does not source a file)
if [ -z "${BOOTDUMP_DIR:-}" ] && [ -f "$LIB/bootdump.conf" ]; then
  BOOTDUMP_DIR=$(sed -n 's/^BOOTDUMP_DIR=//p' "$LIB/bootdump.conf" | tail -n 1 | sed -E "s/^[\"']//; s/[\"']\$//")
fi
OUT=${BOOTDUMP_DIR:-/Users/Shared/bootdump}
[ ! -L "$ROOTDIR$OUT" ] || { echo "refusing: $OUT is a symbolic link"; exit 1; }
# the dumps hold serial numbers and the kernel log; only root reads them (use sudo to open them). Root takes over the
# folder only when install.sh makes it, or when it is empty or holds nothing but boot dumps: a folder that is somebody's
# (a home folder, a shared disk) is not locked, and not handed to root.
if [ ! -e "$ROOTDIR$OUT" ]; then
  mkdir -p "$ROOTDIR$OUT"; TAKE=1
elif [ -z "$(ls -A "$ROOTDIR$OUT" | grep -v -E '^[0-9]{8}-[0-9]{6}Z$|^bootdump\.out$')" ] \
  && [ -z "$(find "$ROOTDIR$OUT" -mindepth 1 -maxdepth 1 \( -type l -o \( ! -type d ! -name bootdump.out \) \) -print | head -n 1)" ]; then
  TAKE=1   # nothing but real boot folders (and the daemon's own log file): no link, no file under a folder's name
else
  TAKE=0; echo "warning: $OUT already holds other files, so its owner and mode stay as they are. bootdump will not write there until the folder is owned by root and nobody else can write it (it logs that at boot and stops). Use an empty folder (BOOTDUMP_DIR) for root-only dumps."
fi
[ "$TAKE" = 0 ] || { chown root:wheel "$ROOTDIR$OUT"; chmod 700 "$ROOTDIR$OUT"; }
install -m 755 -o root -g wheel bootdump.sh "$LIB/bootdump.sh"
install -m 644 -o root -g wheel bootdump.conf.example "$LIB/bootdump.conf.example"
if [ "$OUT" != /Users/Shared/bootdump ] && [ ! -f "$LIB/bootdump.conf" ]; then
  echo "BOOTDUMP_DIR=$OUT" > "$LIB/bootdump.conf"; chown root:wheel "$LIB/bootdump.conf"; chmod 644 "$LIB/bootdump.conf"
fi
install -m 644 -o root -g wheel org.watchthelight.bootdump.plist "$PLIST"
# launchd opens the log file as root: only inside a folder that root took over, else in /var/log
if [ "$TAKE" = 1 ]; then LOGOUT=$OUT/bootdump.out; else LOGOUT=/var/log/bootdump.out; fi
plutil -replace StandardOutPath -string "$LOGOUT" "$PLIST"
plutil -replace StandardErrorPath -string "$LOGOUT" "$PLIST"
# a daemon that is loaded already (a second install, an upgrade) is replaced, so the new script runs now
launchctl bootout system/org.watchthelight.bootdump 2>/dev/null || true
launchctl bootstrap system "$PLIST"
echo "installed; the dumps of this boot land in $OUT/ (readable by root only)"
