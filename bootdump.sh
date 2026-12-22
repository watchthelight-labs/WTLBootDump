#!/bin/bash
# <wtl> project: bootdump | file: bootdump.sh | author: watchthelight </wtl>
# Runs as root at every boot (LaunchDaemon org.watchthelight.bootdump). Saves the kernel message buffer, chosen
# IORegistry classes and sysctls and the WindowServer process at 20, 60, 180 and 300 s after boot (20 s because the
# 128 KiB kernel buffer fills with network lines) into $BOOTDUMP_DIR/<boot time>/, so a boot that never reaches the
# desktop can be read afterwards from another boot or OS. Read-only on the system; it only writes its own folder and
# keeps the newest $BOOTDUMP_KEEP boots.
# Settings: /Library/Application Support/bootdump/bootdump.conf (see bootdump.conf.example), read only when owned by root.
set -u
umask 077   # the dumps hold serial numbers and the kernel log: root only
ROOTDIR=${GUARD_ROOT:-}   # GUARD_ROOT and GUARD_TRUST_UID are for the tests only
# --- trust checks ---
TRUST_UID=${GUARD_TRUST_UID:-0}
# own_ok PATH: not a link, owned by root, not writable by group or others
own_ok() {
  local s
  [ ! -L "$1" ] && [ -e "$1" ] || return 1
  s=$(ls -ldn -- "$1" 2>/dev/null | awk '{print substr($1,1,10), $3}')
  [ "${s##* }" = "$TRUST_UID" ] || return 1
  case ${s%% *} in ?????w*|????????w*) return 1 ;; esac
  return 0
}
# trusted PATH: PATH and every folder above it (down to GUARD_ROOT) pass own_ok. A root daemon runs or reads only such files.
trusted() {
  local p=$1
  case $p in /*) ;; *) return 1 ;; esac
  while [ -n "$p" ] && [ "$p" != / ] && [ "$p" != "$ROOTDIR" ]; do
    own_ok "$p" || return 1
    p=${p%/*}
  done
  return 0
}
# parent_ok PATH: the folder PATH sits in cannot be used to rename or replace it: not a link, owned by root, and either
# sticky (like /Users/Shared) or not writable by group or others
parent_ok() {
  local d s
  d=${1%/*}; [ -n "$d" ] || d=/
  [ ! -L "$d" ] && [ -d "$d" ] || return 1
  s=$(ls -ldn -- "$d" 2>/dev/null | awk '{print substr($1,1,10), $3}')
  [ "${s##* }" = "$TRUST_UID" ] || return 1
  case ${s%% *} in ?????????[tT]) return 0 ;; esac
  case ${s%% *} in ?????w*|????????w*) return 1 ;; esac
  return 0
}
# --- end trust checks ---

CONF=${BOOTDUMP_CONF:-$ROOTDIR/Library/Application Support/bootdump/bootdump.conf}
# sourced as root: only when root owns the file and every folder above it and nobody else can write them
if [ -f "$CONF" ]; then
  if trusted "$CONF"; then . "$CONF"; else echo "bootdump: ignoring $CONF: it, or a folder above it, is not owned by root or can be written by others" >&2; fi
fi
OUT=${BOOTDUMP_DIR:-/Users/Shared/bootdump}
KEEP=${BOOTDUMP_KEEP:-10}
case $KEEP in ''|*[!0-9]*) KEEP=10 ;; esac
[ "$KEEP" -ge 1 ] || KEEP=1   # 0 would delete the dump of this boot
TIMES=${BOOTDUMP_TIMES:-20 60 180 300}
CLASSES=${BOOTDUMP_IOREG_CLASSES-NVRM NVRMDisplay IOFramebuffer}
NAMES=${BOOTDUMP_IOREG_NAMES-GFX0}
SYSCTL=${BOOTDUMP_SYSCTL_GREP-nv}
PRED=${BOOTDUMP_LOG_PREDICATE-'sender CONTAINS[c] "NV" OR eventMessage CONTAINS "NVRM"'}
BOOT=$(sysctl -n kern.boottime | sed -E 's/^\{ sec = ([0-9]+),.*/\1/')
D="$OUT/$(date -u -r "$BOOT" +%Y%m%d-%H%M%SZ)"
# root writes only into folders that root owns and others cannot write to, so a link or a swapped name in a folder a user
# owns cannot redirect it. The output folder is made when it is missing; its parent must not let a user rename it either
# (root owns it and it is sticky, like /Users/Shared, or no one else can write it).
[ -e "$OUT" ] || mkdir -p "$OUT"
own_ok "$OUT" && parent_ok "$OUT" || { echo "bootdump: not writing: $OUT is a link, or is not owned by root, or can be written by others (or its parent can be changed by others)" >&2; exit 1; }
mkdir -p "$D" || exit 1
own_ok "$D" || { echo "bootdump: not writing: $D is a link or not owned by root, or can be written by others" >&2; exit 1; }
{ echo "boot $(date -u -r "$BOOT")"; sw_vers; uname -a; sysctl -n kern.bootargs; csrutil status 2>&1; } > "$D/00-info.txt"
for t in $TIMES; do
  [ ! -e "$D/dmesg-$t.txt" ] || continue   # this snapshot was taken already (the daemon ran twice in this boot)
  now=$(date +%s); wait=$((BOOT + t - now)); [ "$wait" -gt 0 ] && sleep "$wait"
  dmesg > "$D/dmesg-$t.txt" 2>&1
  for c in $CLASSES; do ioreg -l -w0 -r -c "$c" > "$D/ioreg-$(echo "$c" | tr '[:upper:]' '[:lower:]')-$t.txt" 2>&1; done
  for n in $NAMES; do ioreg -l -w0 -r -n "$n" > "$D/ioreg-$(echo "$n" | tr '[:upper:]' '[:lower:]')-$t.txt" 2>&1; done
  [ -n "$SYSCTL" ] && sysctl debug 2>/dev/null | grep -i "$SYSCTL" > "$D/sysctl-debug-$t.txt"
  pgrep -lf WindowServer > "$D/ws-$t.txt" 2>&1
  sync
done
[ -n "$PRED" ] && log show --last boot --style compact --predicate "$PRED" > "$D/log.txt" 2>&1
sync
# only the folders this script makes (<date>-<time>Z), never anything else that sits in the output folder
# (a link, or anything that is not a folder, is left alone)
ls -1dt "$OUT"/*/ 2>/dev/null | grep -E '/[0-9]{8}-[0-9]{6}Z/?$' | tail -n +$((KEEP + 1)) | while read -r old; do
  old=${old%/}; { [ -L "$old" ] || [ ! -d "$old" ]; } || rm -r "$old"
done
