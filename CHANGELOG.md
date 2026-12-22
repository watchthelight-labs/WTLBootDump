# Changelog

## Unreleased

- The default log predicate lost its quotes in the shell, so `log show` got a broken predicate and `log.txt` stayed empty unless you set one yourself. It is single-quoted now.
- Pruning deletes only folders named like a boot dump, and `BOOTDUMP_KEEP` is checked: a non-number counts as 10 and 0 as 1, so the dump of the current boot is never removed.
- The dumps are mode 600 in folders of mode 700 (root only), because they hold serial numbers and the kernel log. `install.sh` sets the output folder to 700, including on an upgrade, but only when it made the folder or the folder is empty or holds nothing but boot dumps. Any other folder is left as it is, with a warning.
- The config is read only when root owns it and every folder above it and nobody else can write them.
- `install.sh` boots the old daemon out before it bootstraps the new one, so a second install runs the new script. It reads an existing config as text instead of sourcing it as root. A snapshot that exists already is skipped.
- Every command runs under a time limit (`dmesg`, `ioreg`, `sysctl`, `sync`, `log show`, `pgrep`, and the four in `00-info.txt`) (`BOOTDUMP_CMD_TIMEOUT`, `BOOTDUMP_LOG_TIMEOUT`). A command that hangs is killed and noted in its file, and the later snapshots still happen. Not run on hardware.
- Root writes only into an output folder that root owns and that others cannot write, in a folder that root owns and that is either sticky (`/Users/Shared`) or not writable by others (a folder owned by a user does not qualify, because the user can rename the output folder there), and only into a boot folder of the same kind. A trailing slash on a folder name does not change which folder is checked. Otherwise `bootdump.sh` says so on stderr and stops. A link at either name is never followed. `install.sh` counts a folder as "only boot dumps" only when every entry is a real folder (a link or a file under a dump's name makes it "other files"), and for a folder with other files in it the daemon's log goes to `/var/log/bootdump.out`. Pruning needs the full `YYYYMMDD-HHMMSSZ` name and skips links. Not run on hardware.
- `uninstall.sh` also removes `/var/log/bootdump.out`, the daemon log that `install.sh` uses for a folder it does not take over.
- Tests: `bash tests/run.sh` runs the scripts against stub commands and a fake root folder, on Linux or macOS. Not run on hardware.

## 0.1.0 (2026-10-19)

- First public version of the boot dump daemon used on the Legion 5 15IAX10 Hackintosh since 2026-10-16.
- Settings file (`bootdump.conf`, read only when root owns it) for the output folder, boots to keep, snapshot times, IORegistry classes and names, sysctl filter and log predicate. The defaults are the values the original used.
- Output in `/Users/Shared/bootdump/`; file names follow the class names (`ioreg-ioframebuffer-<t>.txt`, `sysctl-debug-<t>.txt`, `log.txt`).
- `uninstall.sh`.
