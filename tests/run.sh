#!/bin/bash
# <wtl> project: bootdump | file: tests/run.sh | author: watchthelight </wtl>
# Host tests for bootdump.sh and install.sh. They run on Linux and on macOS with stub commands in a PATH folder and a
# fake root folder (GUARD_ROOT), and change nothing outside a temporary folder. Needs bash.
#   bash tests/run.sh
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/bootdump-test.XXXXXX")
trap '[ -n "${KEEP_TEST_TMP:-}" ] || rm -rf "$BASE"' EXIT
FAILS=0; N=0
ok()   { N=$((N + 1)); echo "ok   $1"; }
fail() { N=$((N + 1)); FAILS=$((FAILS + 1)); echo "FAIL $1${2:+: $2}"; }
check() { local name=$1; shift; if "$@"; then ok "$name"; else fail "$name"; fi; }
has() { grep -q -- "$2" "$1" 2>/dev/null; }
nothas() { ! grep -q -- "$2" "$1" 2>/dev/null; }
mode() { ls -ldn "$1" | cut -c1-10; }
ORIGPATH=$PATH

# new_env: a fresh fake machine: root folder $R, output folder $OUT, stubs in $T/bin
new_env() {
  T=$(mktemp -d "$BASE/t.XXXXXX"); R=$T/root; OUT=$T/out; CALLS=$T/calls.log; : > "$CALLS"
  mkdir -p "$T/bin" "$R/Library/Application Support/bootdump" "$R/Library/LaunchDaemons" "$OUT"
  chmod 755 "$R/Library/Application Support/bootdump"
  make_stubs
  export PATH="$T/bin:$ORIGPATH" GUARD_ROOT=$R GUARD_TRUST_UID=$(id -u) BOOTDUMP_DIR=$OUT BOOTDUMP_TIMES=0 STUB_CALLS=$CALLS STUB_T=$T
  unset BOOTDUMP_KEEP BOOTDUMP_LOG_PREDICATE BOOTDUMP_CONF STUB_ROOT_ID STUB_HANG STUB_HANG_INFO STUB_HANG_DMESG STUB_HANG_LOG BOOTDUMP_IOREG_CLASSES BOOTDUMP_IOREG_NAMES BOOTDUMP_CMD_TIMEOUT BOOTDUMP_LOG_TIMEOUT
  : > "$T/dmesgn"
}
make_stubs() {
  local b=$T/bin
  w() { cat > "$b/$1"; chmod 755 "$b/$1"; }
  w sysctl <<'X'
#!/bin/bash
case "$*" in *kern.boottime*) echo "{ sec = 1000, usec = 5 } Thu Jan  1 00:16:40 1970" ;; *kern.bootargs*) [ -z "${STUB_HANG_INFO:-}" ] || sleep "$STUB_HANG_INFO"; echo "-v" ;; debug*) echo "debug.nvrm = 1" ;; esac
X
  w date <<'X'
#!/bin/bash
# BSD date takes -u -r SECONDS; GNU date needs -d @SECONDS
if [ "$1" = -u ] && [ "$2" = -r ] && ! /bin/date -u -r "$3" +%Y 2>/dev/null | grep -q 1970; then exec /bin/date -u -d "@$3" "${@:4}"; fi
exec /bin/date "$@"
X
  w dmesg <<'X'
#!/bin/bash
[ -z "${STUB_HANG_DMESG:-}" ] || sleep "$STUB_HANG_DMESG"
n=$(( $(cat "$STUB_T/dmesgn") + 1 )); echo "$n" > "$STUB_T/dmesgn"; echo "dmesg run $n"
X
  # sw_vers, csrutil and pgrep can be made to hang with STUB_HANG_INFO=<seconds>
  for c in sw_vers csrutil pgrep sync; do w $c <<'X'
#!/bin/bash
[ -z "${STUB_HANG_INFO:-}" ] || sleep "$STUB_HANG_INFO"
echo stub
X
  done
  # ioreg, dmesg and log can be made to hang with STUB_HANG=<seconds>
  w ioreg <<'X'
#!/bin/bash
[ -z "${STUB_HANG:-}" ] || sleep "$STUB_HANG"
echo stub
X
  w log <<'X'
#!/bin/bash
{ echo log; for a; do printf 'ARG<<%s>>\n' "$a"; done; } >> "$STUB_T/log.args"
[ -z "${STUB_HANG_LOG:-}" ] || sleep "$STUB_HANG_LOG"
X
  w id <<'X'
#!/bin/bash
if [ "$1" = -u ] && [ -n "${STUB_ROOT_ID:-}" ]; then echo 0; else exec /usr/bin/id "$@"; fi
X
  w install <<'X'
#!/bin/bash
while [ "${1:-}" = -m ] || [ "${1:-}" = -o ] || [ "${1:-}" = -g ]; do shift 2; done
cp "$1" "$2"
X
  w chown <<'X'
#!/bin/bash
exit 0
X
  w plutil <<'X'
#!/bin/bash
echo "plutil $*" >> "$STUB_CALLS"
X
  w launchctl <<'X'
#!/bin/bash
echo "launchctl $*" >> "$STUB_CALLS"
X
}
run() { bash "$HERE/bootdump.sh" > "$T/out.txt" 2>&1; RC=$?; }
D=19700101-001640Z   # the folder of the boot the stubs report

echo "== the default log predicate keeps its quotes"
new_env; run
check "bootdump: exit 0" [ "$RC" = 0 ]
check "predicate: one argument, quotes intact" has "$T/log.args" 'ARG<<sender CONTAINS\[c\] "NV" OR eventMessage CONTAINS "NVRM">>'
new_env; BOOTDUMP_LOG_PREDICATE='process == "x"' run
check "predicate from the environment is used as given" has "$T/log.args" 'ARG<<process == "x">>'
new_env; BOOTDUMP_LOG_PREDICATE= run
check "empty predicate: no log query" [ ! -e "$T/log.args" ]

echo "== only boot folders are pruned"
new_env; for i in 01 02 03 04 05; do mkdir "$OUT/2020${i}01-000000Z"; touch -t 2020${i}010000 "$OUT/2020${i}01-000000Z"; done
mkdir "$OUT/keepme"; echo x > "$OUT/keepme/file"; echo x > "$OUT/notes.txt"
BOOTDUMP_KEEP=2 run
check "prune: this boot's folder is kept" [ -d "$OUT/$D" ]
check "prune: two boot folders are left" [ "$(ls -d "$OUT"/[0-9]*-[0-9]*Z | wc -l | tr -d ' ')" = 2 ]
check "prune: a folder that is not a dump stays" [ -f "$OUT/keepme/file" ]
check "prune: a file stays" [ -f "$OUT/notes.txt" ]
new_env; mkdir "$OUT/20200101-000000Z"; touch -t 202001010000 "$OUT/20200101-000000Z"
BOOTDUMP_KEEP=0 run
check "KEEP=0: this boot's dump survives" [ -f "$OUT/$D/dmesg-0.txt" ]
new_env; BOOTDUMP_KEEP='1; echo' run
check "KEEP that is not a number: falls back, still runs" [ "$RC" = 0 ] && [ -f "$OUT/$D/dmesg-0.txt" ]

echo "== only real boot folders, named like a boot, are pruned"
new_env; mkdir "$OUT/2020-notes-2Z" "$OUT/20200101-000000Z" "$T/target"; echo x > "$T/target/file"
ln -s "$T/target" "$OUT/20190101-000000Z"
touch -t 201901010000 "$OUT/2020-notes-2Z"; touch -t 202001010000 "$OUT/20200101-000000Z"
BOOTDUMP_KEEP=1 run
check "prune: a folder with a looser name stays" [ -d "$OUT/2020-notes-2Z" ]
check "prune: the old boot folder is gone" [ ! -d "$OUT/20200101-000000Z" ]
check "prune: a link named like a boot is not followed" [ -f "$T/target/file" ]

echo "== root writes only into a folder that root owns and others cannot write"
new_env; chmod 777 "$OUT"
run
check "output folder writable by others: nothing written" [ ! -e "$OUT/$D" ] && [ "$RC" != 0 ]
check "output folder writable by others: says so" has "$T/out.txt" "not writing"
new_env; mkdir "$T/elsewhere"; rm -r "$OUT"; ln -s "$T/elsewhere" "$OUT"
run
check "output folder is a link: nothing written through it" [ -z "$(ls -A "$T/elsewhere")" ] && has "$T/out.txt" "not writing"
new_env; mkdir "$T/elsewhere"; ln -s "$T/elsewhere" "$OUT/$D"
run
check "boot folder is a link: nothing written through it" [ -z "$(ls -A "$T/elsewhere")" ] && has "$T/out.txt" "not writing"
new_env; mkdir -p "$OUT/$D"; chmod 777 "$OUT/$D"
run
check "boot folder writable by others: nothing written" [ -z "$(ls -A "$OUT/$D")" ] && has "$T/out.txt" "not writing"
new_env; chmod 700 "$OUT"
run
check "a folder of root with mode 700: written as before" [ "$RC" = 0 ] && [ -f "$OUT/$D/dmesg-0.txt" ]
new_env; rm -r "$OUT"
run
check "a missing output folder is made, root only" [ -f "$OUT/$D/dmesg-0.txt" ] && [ "$(mode "$OUT")" = "drwx------" ]

echo "== the folder that holds the output folder must not let a user rename it"
# parent_ok on folders owned by this user: with GUARD_TRUST_UID set to this user the folder counts as root's, with another
# number it belongs to somebody else (who could rename the output folder and put a link of their own in its place)
pk() { # MODE TRUST_UID [link]: accept or refuse for a folder x inside a parent with this mode
  local d
  rm -r "$BASE/pk" 2>/dev/null; mkdir -p "$BASE/pk/real/x"; chmod "$1" "$BASE/pk/real"
  d=$BASE/pk/real/x
  if [ "${3:-}" = link ]; then ln -s "$BASE/pk/real" "$BASE/pk/lnk"; d=$BASE/pk/lnk/x; fi
  if [ "${3:-}" = slash ]; then d=$d/; fi
  if [ "${3:-}" = slashes ]; then d=$d//; fi
  ( ROOTDIR=$BASE/none; GUARD_TRUST_UID=$2; eval "$(sed -n '/^# --- trust checks ---/,/^# --- end trust checks ---/p' "$HERE/bootdump.sh")"; type parent_ok >/dev/null 2>&1 || eval "$(sed -n '/^parent_ok() {/,/^}/p' "$HERE/bootdump.sh")"; parent_ok "$d" && echo accept || echo refuse )
}
UIDN=$(id -u)
check "parent: owned by root, 755: accepted" [ "$(pk 755 "$UIDN")" = accept ]
check "parent: owned by root, sticky 1777 (like /Users/Shared): accepted" [ "$(pk 1777 "$UIDN")" = accept ]
check "parent: 777 without sticky: refused" [ "$(pk 777 "$UIDN")" = refuse ]
check "parent: 775: refused" [ "$(pk 775 "$UIDN")" = refuse ]
check "parent: owned by somebody else, 755 (a user's home folder): refused" [ "$(pk 755 99999)" = refuse ]
check "parent: owned by somebody else, sticky 1777: refused" [ "$(pk 1777 99999)" = refuse ]
check "parent: a link: refused" [ "$(pk 755 "$UIDN" link)" = refuse ]
check "parent: 777 without sticky, name with a trailing slash: refused" [ "$(pk 777 "$UIDN" slash)" = refuse ]
check "parent: 777 without sticky, name with two trailing slashes: refused" [ "$(pk 777 "$UIDN" slashes)" = refuse ]
check "parent: 755 owned by root, name with a trailing slash: accepted" [ "$(pk 755 "$UIDN" slash)" = accept ]
new_env; chmod 777 "$T"
run
check "output folder in a 777 folder: nothing written" [ ! -e "$OUT/$D" ] && [ "$RC" != 0 ] && has "$T/out.txt" "not writing"
new_env; chmod 1777 "$T"
run
check "output folder in a sticky folder: written" [ "$RC" = 0 ] && [ -f "$OUT/$D/dmesg-0.txt" ]
new_env; chmod 755 "$T"
run
check "output folder in a 755 folder of root: written" [ "$RC" = 0 ] && [ -f "$OUT/$D/dmesg-0.txt" ]

echo "== uninstall.sh removes what install.sh made"
new_env; export STUB_ROOT_ID=1
mkdir -p "$R/var/log" "$R/Users/Shared/bootdump"; echo log > "$R/var/log/bootdump.out"; echo x > "$R/Library/LaunchDaemons/org.watchthelight.bootdump.plist"
( cd "$HERE" && bash ./uninstall.sh ) > "$T/uninst.out" 2>&1; URC=$?
check "uninstall: exit 0" [ "$URC" = 0 ]
check "uninstall: the plist, the script folder and the daemon log are gone" [ ! -e "$R/Library/LaunchDaemons/org.watchthelight.bootdump.plist" ] && [ ! -e "$R/Library/Application Support/bootdump" ] && [ ! -e "$R/var/log/bootdump.out" ]
check "uninstall: the dumps stay" [ -d "$R/Users/Shared/bootdump" ]
check "uninstall: the daemon is booted out" has "$CALLS" "launchctl bootout system/org.watchthelight.bootdump"
check "uninstall: the message names the log in the output folder" has "$T/uninst.out" "bootdump.out"
unset STUB_ROOT_ID

echo "== the dumps are private"
new_env; ( umask 022; run )
check "files are mode 600" [ "$(mode "$OUT/$D/dmesg-0.txt")" = "-rw-------" ]
check "the boot folder is mode 700" [ "$(mode "$OUT/$D")" = "drwx------" ]

echo "== config files root does not own are ignored"
new_env; printf 'BOOTDUMP_KEEP=1\nBOOTDUMP_TIMES="0 0"\n' > "$R/Library/Application Support/bootdump/bootdump.conf"; chmod 644 "$R/Library/Application Support/bootdump/bootdump.conf"
mkdir "$OUT/20200101-000000Z"; touch -t 202001010000 "$OUT/20200101-000000Z"
run
check "trusted config: used (KEEP=1 pruned the old boot)" [ ! -d "$OUT/20200101-000000Z" ]
new_env; printf 'touch "%s/pwned"\n' "$T" > "$R/Library/Application Support/bootdump/bootdump.conf"; chmod 666 "$R/Library/Application Support/bootdump/bootdump.conf"
run
check "config writable by others: not run" [ ! -e "$T/pwned" ]
check "config writable by others: says so" has "$T/out.txt" "ignoring"
new_env; printf 'touch "%s/pwned"\n' "$T" > "$R/Library/Application Support/bootdump/bootdump.conf"; chmod 777 "$R/Library/Application Support/bootdump"
run
check "config in a folder writable by others: not run" [ ! -e "$T/pwned" ]

echo "== a command that hangs does not stop the later snapshots"
new_env; export BOOTDUMP_CMD_TIMEOUT=1 BOOTDUMP_LOG_TIMEOUT=1 BOOTDUMP_IOREG_CLASSES=NVRM BOOTDUMP_IOREG_NAMES=
START=$(date +%s); STUB_HANG=8 STUB_HANG_DMESG=8 STUB_HANG_LOG=8 run; END=$(date +%s)
check "hung ioreg, dmesg and log: the run ends within a bounded time" [ $((END - START)) -lt 7 ]
check "hung commands: the sysctl and window server files are still written" [ -f "$OUT/$D/ws-0.txt" ] && [ -f "$OUT/$D/sysctl-debug-0.txt" ]
check "hung commands: the log query was started" [ -f "$T/log.args" ]
check "hung commands: a skipped command is noted" has "$OUT/$D/dmesg-0.txt" "time limit"
unset BOOTDUMP_CMD_TIMEOUT BOOTDUMP_LOG_TIMEOUT BOOTDUMP_IOREG_CLASSES BOOTDUMP_IOREG_NAMES
new_env; export BOOTDUMP_CMD_TIMEOUT=5
run
check "quick commands: no time limit note" nothas "$OUT/$D/dmesg-0.txt" "time limit"
unset BOOTDUMP_CMD_TIMEOUT

echo "== the info commands and pgrep run under the time limit too"
new_env; export BOOTDUMP_CMD_TIMEOUT=1 BOOTDUMP_IOREG_CLASSES=NVRM BOOTDUMP_IOREG_NAMES=
START=$(date +%s); STUB_HANG_INFO=8 run; END=$(date +%s)
check "hung sw_vers, sysctl, csrutil and pgrep: the run ends within a bounded time" [ $((END - START)) -lt 12 ]
check "hung info commands: the later snapshots are still written" [ -f "$OUT/$D/dmesg-0.txt" ] && [ -f "$OUT/$D/ws-0.txt" ]
check "hung info commands: the notes are in 00-info.txt" has "$OUT/$D/00-info.txt" "sw_vers was killed" && has "$OUT/$D/00-info.txt" "csrutil was killed"
check "hung pgrep: noted in its file" has "$OUT/$D/ws-0.txt" "pgrep was killed"
unset BOOTDUMP_CMD_TIMEOUT BOOTDUMP_IOREG_CLASSES BOOTDUMP_IOREG_NAMES
new_env; run
check "quick info commands: 00-info.txt has their output and no note" has "$OUT/$D/00-info.txt" "stub" && nothas "$OUT/$D/00-info.txt" "time limit"

echo "== a second run in the same boot keeps the first snapshots"
new_env; run; first=$(cat "$OUT/$D/dmesg-0.txt"); run
check "second run: snapshot not overwritten" [ "$(cat "$OUT/$D/dmesg-0.txt")" = "$first" ]

echo "== install.sh"
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"
mkdir -p "$R/Users/Shared/bootdump"; chmod 755 "$R/Users/Shared/bootdump"
printf 'touch "%s/pwned"\nBOOTDUMP_DIR="%s/elsewhere"\n' "$T" "$T" > "$R/Library/Application Support/bootdump/bootdump.conf"
( cd "$HERE" && bash ./install.sh ) > "$T/inst.out" 2>&1; IRC=$?
check "install: exit 0" [ "$IRC" = 0 ]
check "install: an existing config is read as text, never run" [ ! -e "$T/pwned" ] && [ -d "$R$T/elsewhere" ]
check "install: the output folder from the config is made" [ -d "$R$T/elsewhere" ]
check "install: the output folder is mode 700" [ "$(mode "$R$T/elsewhere")" = "drwx------" ]
check "install: the daemon is booted out before it is bootstrapped" [ "$(grep -n 'launchctl' "$CALLS" | head -1 | grep -c bootout)" = 1 ] && has "$CALLS" "launchctl bootstrap system"
check "install: the script is in place" [ -f "$R/Library/Application Support/bootdump/bootdump.sh" ]

echo "== install.sh and an output folder that is not its own"
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"
mkdir -p "$R/Users/Shared/bootdump"; mkdir -p "$R$T/home"; chmod 755 "$R$T/home"; echo mine > "$R$T/home/notes.txt"
( cd "$HERE" && BOOTDUMP_DIR=$T/home bash ./install.sh ) > "$T/inst.out" 2>&1
check "install: a folder with other files keeps its mode" [ "$(mode "$R$T/home")" = "drwxr-xr-x" ] && has "$T/inst.out" "installed"
check "install: a folder with other files: a warning" has "$T/inst.out" "already holds other files"
check "install: a folder with other files: the daemon is still installed" has "$CALLS" "launchctl bootstrap system"
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"
mkdir -p "$R$T/old"; chmod 755 "$R$T/old"; mkdir "$R$T/old/20200101-000000Z"; echo x > "$R$T/old/bootdump.out"
( cd "$HERE" && BOOTDUMP_DIR=$T/old bash ./install.sh ) > "$T/inst.out" 2>&1
check "install: a folder with only boot dumps becomes mode 700" [ "$(mode "$R$T/old")" = "drwx------" ]
check "install: ... and the daemon's log file goes inside it" has "$CALLS" "StandardOutPath -string $T/old/bootdump.out"
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"
mkdir -p "$R$T/empty"; chmod 755 "$R$T/empty"
( cd "$HERE" && BOOTDUMP_DIR=$T/empty bash ./install.sh ) > "$T/inst.out" 2>&1
check "install: an empty folder becomes mode 700" [ "$(mode "$R$T/empty")" = "drwx------" ]
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"; mkdir -p "$R$T/real"; ln -s "$T/real" "$R$T/link"
( cd "$HERE" && BOOTDUMP_DIR=$T/link bash ./install.sh ) > "$T/inst.out" 2>&1; IRC=$?
check "install: an output folder that is a link is refused" [ "$IRC" != 0 ] && has "$T/inst.out" "symbolic link" && [ ! -e "$R/Library/LaunchDaemons/org.watchthelight.bootdump.plist" ]
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"
mkdir -p "$R$T/linked"; chmod 755 "$R$T/linked"; mkdir "$T/other"; ln -s "$T/other" "$R$T/linked/20200101-000000Z"
( cd "$HERE" && BOOTDUMP_DIR=$T/linked bash ./install.sh ) > "$T/inst.out" 2>&1
check "install: a link named like a boot folder is not 'only boot dumps'" [ "$(mode "$R$T/linked")" = "drwxr-xr-x" ] && has "$T/inst.out" "already holds other files"
check "install: such a folder gets no log file of root's inside it" has "$CALLS" "StandardOutPath -string /var/log/bootdump.out"
new_env; export STUB_ROOT_ID=1; unset BOOTDUMP_DIR; chmod 755 "$R"
mkdir -p "$R$T/fake"; chmod 755 "$R$T/fake"; echo x > "$R$T/fake/20200101-000000Z"
( cd "$HERE" && BOOTDUMP_DIR=$T/fake bash ./install.sh ) > "$T/inst.out" 2>&1
check "install: a file named like a boot folder is not 'only boot dumps'" [ "$(mode "$R$T/fake")" = "drwxr-xr-x" ]
unset STUB_ROOT_ID

echo
echo "$((N - FAILS)) of $N passed"
[ "$FAILS" = 0 ]
