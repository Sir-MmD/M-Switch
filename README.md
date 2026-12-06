# M-Switch
(Mirror Switch Tool for Kali Linux)

## What is M-Switch?
M-Switch tests the official Kali Linux mirrors, ranks them by speed and points apt at the fastest one. It has the look of Arch Linux's pacman: `::` headers, `(1/3)` steps and Pac-Man eating dots in the progress bars.

| Supported OS | Status |
|:-:|:-:|
| **Kali Linux 2026.2 and newer** (deb822 `sources.list.d/kali.sources`) | ✅ |
| **Older Kali Linux** (one-line `sources.list` and `sources.list.d/*.list`) | ✅ |

It needs **bash 4 or newer**. Everything else it uses ships with every Kali install. It runs on systems as old as bash 4.3 and apt 1.0.

It uses **curl**. When curl is not installed, M-Switch uses its own static copy from [`bin/`](bin) (amd64 and arm64, from [stunnel/static-curl](https://github.com/stunnel/static-curl)). It takes the copy from `bin/` next to the script, or downloads it from this repository with wget or apt's own downloader, and runs it only after its SHA-256 matches the hash pinned in the script. The copy is kept in `/var/cache/m-switch/` for the next run. See [`bin/README.md`](bin/README.md) for where the binaries come from and how their hashes were checked.

The built-in mirror list comes from the official Kali mirrors (https://http.kali.org/README?mirrorstats), with the correct path for each one.

### Run
As root:
```
bash <(curl -Ls https://raw.githubusercontent.com/Sir-MmD/M-Switch/main/m-switch.sh)
```
With sudo:
```
curl -Lso m-switch.sh https://raw.githubusercontent.com/Sir-MmD/M-Switch/main/m-switch.sh
sudo bash m-switch.sh
```
Without curl (M-Switch then uses its own copy):
```
wget -qO m-switch.sh https://raw.githubusercontent.com/Sir-MmD/M-Switch/main/m-switch.sh
sudo bash m-switch.sh
```
or `git clone https://github.com/Sir-MmD/M-Switch` and run `sudo bash M-Switch/m-switch.sh`.

### How the mirrors are ranked
1. Every mirror is tested in parallel, 16 at a time. Each test makes 3 requests over one connection for the start of the repository's `InRelease` file, and the fastest answer counts as the mirror's latency. This proves the mirror really serves Kali and shows how fresh it is.
2. A watchdog stops tests that hang, and mirrors with a network error get one more try.
3. Mirrors more than a day behind the newest one are skipped, since they serve outdated packages.
4. The 5 mirrors with the lowest latency (plus the one you use now) get a download speed test, one at a time so they don't share your bandwidth: up to 8 MiB or 6 seconds each.
5. The fastest download wins.

### Safety
- Before every change, all apt source files are backed up to `/var/backups/m-switch/` (the last 10 backups are kept). Restore one from the menu or with `--restore`.
- After switching, M-Switch runs `apt-get update`. If the new mirror fails, it rolls back on its own.
- Only the Kali entries change. Options such as `signed-by`, suites, components and other repositories stay as they are.

### Kali signing key
Kali replaced its archive signing key in April 2025, and systems installed before then can no longer run `apt update`. M-Switch detects this and offers to install the new keyring from archive.kali.org, after checking it against Kali's published keyring.

### Options
```
Usage: m-switch.sh [operation] [options]

Without an operation, M-Switch opens its menu.

Operations:
  -a, --auto            rank the mirrors and switch to the fastest
  -t, --test            rank the mirrors, change nothing
  -m, --mirror <name>   switch to one mirror: a number from --list, a host
                        name, or a full URL such as https://host/kali
  -o, --official        switch back to Kali's redirector (http.kali.org)
  -b, --backup          back up the apt sources
  -r, --restore         restore a backup (the newest one with --yes)
  -k, --keyring         check the Kali archive keyring and repair it
  -s, --status          show the system, the apt sources and the mirror
  -l, --list            list the built-in mirrors

Options:
      --http, --https   protocol for the tests and the new mirror
                        (default: the one your sources use now)
  -j, --jobs <n>        mirrors to test at once (default: 16)
  -y, --yes, --noconfirm
                        answer every question with its default
      --no-update       do not run apt-get update after a change
      --no-color        no colors (NO_COLOR is honored too)
      --no-candy        plain progress bars, no Pac-Man
  -h, --help            show this help
  -V, --version         show the version
```

### Screenshots
The menu:

![](menu.png)

Testing the mirrors, 16 at a time, while Pac-Man eats the progress bar:

![](progress.png)

The results:

![](test_mirrors.png)

Switching to the fastest mirror:

![](switch.png)
