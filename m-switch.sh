#!/usr/bin/env bash
#
# M-Switch: Kali Linux mirror switcher
# Author: MmD (https://github.com/Sir-MmD/M-Switch)
#
# Ranks the official Kali mirrors and points apt at the fastest one.
# Works on old and new Kali: one-line sources (/etc/apt/sources.list and
# sources.list.d/*.list) and the deb822 sources.list.d/kali.sources file
# that Kali uses since 2026.2. Needs bash 4 or newer. Uses curl, and on
# systems without it a static curl kept in this repository (bin/).

if [ -z "${BASH_VERSION:-}" ]; then
    echo "error: M-Switch needs bash. Run it with: bash $0" >&2
    exit 1
fi
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "error: M-Switch needs bash 4 or newer (this is bash $BASH_VERSION)." >&2
    exit 1
fi

VERSION="2.0.0"
REPO_URL="https://github.com/Sir-MmD/M-Switch"

OFFICIAL_MIRROR="http.kali.org/kali"          # Kali's own redirector
KEYRING_FILE="/usr/share/keyrings/kali-archive-keyring.gpg"
KEYRING_URL="https://archive.kali.org/archive-keyring.gpg"
# SHA-256 of the keyring Kali published in April 2025 (old and new signing key).
KEYRING_SHA256="42a247ff5a26869e3739b6d3ad125938bb5da8e7bb43ed0791d2a190cd09c64f"
KALI_KEY_ID="ED65462EC8D5E4C5"                # Kali archive signing key (2025)
BACKUP_ROOT="/var/backups/m-switch"
LEGACY_BACKUP="/etc/apt/sources.list.backup"  # written by M-Switch 1.x
BACKUP_KEEP=10

JOBS=16              # mirrors tested at once
PROBE_SAMPLES=3      # requests per mirror on one connection; the best counts
PROBE_DEADLINE=8     # seconds one mirror's test may take in total
PROBE_RETRIES=1      # extra tries after a network error
SPEED_TOP=5          # fastest answering mirrors that get a speed test
SPEED_BYTES=8388608  # most bytes downloaded per speed test (8 MiB)
SPEED_TIMEOUT=6      # most seconds per speed test
SPEED_FILE="dists/kali-rolling/main/binary-amd64/Packages.gz"
STALE_SECS=86400     # mirrors this far behind the newest one are skipped
CONNECT_TIMEOUT=4

# curl for systems that have none: static builds of curl from
# https://github.com/stunnel/static-curl (release 8.23.0-1, musl), kept in
# this repository's bin/ folder. See bin/README.md for how they were checked.
CURL_BUNDLE_VERSION="8.23.0"
# M_SWITCH_CURL_URL can point at another copy of bin/ (a fork or a local
# server); the pinned hashes below are checked whatever the source.
CURL_BUNDLE_URL="${M_SWITCH_CURL_URL:-https://raw.githubusercontent.com/Sir-MmD/M-Switch/main/bin}"
CURL_SHA256_AMD64="715f85aae6d9caeca203f7c1f8697b02193c53f8dd6112d54647f0777290f23e"
CURL_SHA256_ARM64="3a7c6818343f1b5184047bb484cb3cff7d5ede35a2713a6ef61030b422d8d6fc"
CURL_CACHE="/var/cache/m-switch"

# Official Kali mirrors, checked on 2026-12-06, sorted by country name.
# Format: "<country> <protocols> <host/path>"
#   country:   ISO code of where the mirror is (CDN: served from many places)
#   protocols: hs = http and https, h = http only
MIRRORS=(
    "CDN hs kali.download/kali"
    "AM  hs kali.itsec.am/kali"
    "AM  hs kali.mirror1.gnc.am/kali"
    "AM  hs kali.mirror2.gnc.am/kali"
    "AZ  hs mirror.ourhost.az/kali"
    "AZ  hs mirror.yer.az/kali"
    "BG  hs mirror.telepoint.bg/kali"
    "BG  hs mirrors.netix.net/kali"
    "CA  hs kali.mirror.rafal.ca/kali"
    "CL  hs elmirror.cl/kali"
    "CN  hs mirror.nju.edu.cn/kali"
    "CN  hs mirror.nyist.edu.cn/kali"
    "CN  hs mirrors.neusoft.edu.cn/kali"
    "CN  hs mirrors.qlu.edu.cn/kali"
    "CN  hs mirrors.tuna.tsinghua.edu.cn/kali"
    "CN  hs mirrors.ustc.edu.cn/kali"
    "CZ  hs mirror.karneval.cz/pub/linux/kali"
    "DK  hs mirror.it-privat.dk/kali"
    "DK  hs mirrors.dotsrc.org/kali"
    "EC  hs mirror.cedia.org.ec/kali"
    "EE  hs mirror.cspacehostings.com/kali"
    "FR  hs archive-4.kali.org/kali"
    "FR  h  ftp.free.fr/pub/kali"
    "FR  hs mirror.fr.cdn-perfprod.com/kali"
    "DE  hs eu.mirror.ionos.com/linux/distributions/kali/kali"
    "DE  hs ftp.halifax.rwth-aachen.de/kali"
    "DE  hs mirror.netcologne.de/kali"
    "DE  hs mirror.nl.cdn-perfprod.com/kali"
    "DE  hs mirror.pyratelan.org/kali"
    "DE  hs mirror.vsm.sh/kali"
    "GR  hs ftp.cc.uoc.gr/mirrors/linux/kali/kali"
    "IN  hs mirrors.esto.network/kali"
    "IT  hs kali.mirror.garr.it/kali"
    "JP  hs ftp.jaist.ac.jp/pub/Linux/kali"
    "JP  hs ftp.riken.jp/Linux/kali"
    "JP  hs ftp.yz.yamagata-u.ac.jp/pub/linux/kali"
    "JP  hs mirror.hashy0917.net/kali"
    "LV  hs kali.koyanet.lv/kali"
    "NL  hs ftp.nluug.nl/os/Linux/distr/kali"
    "NL  hs mirror.hacker.nl/kali"
    "NC  hs mirror.lagoon.nc/kali"
    "NZ  hs hlzmel.fsmg.org.nz/kali"
    "NZ  hs mirror.2degrees.nz/kali"
    "NZ  hs wlglam.fsmg.org.nz/kali"
    "PT  hs mirror.randhost.com/kali"
    "RU  hs mirror.truenetwork.ru/kali"
    "RS  hs mirror1.sox.rs/kali/kali"
    "SG  h  mirror.aktkn.sg/kali"
    "SG  hs mirror.freedif.org/kali"
    "SG  hs mirror.sg.gs/kali"
    "ZA  hs mirror.africloud.com/kali"
    "KR  hs mirror.keiminem.com/kali"
    "KR  hs mirror.krfoss.org/kali"
    "KR  hs mirror.siwoo.org/kali"
    "KR  hs mirror.techlabs.co.kr/kali"
    "KR  hs mirror.wane.kr/kali"
    "KR  h  mirror.wonchan.net/kali"
    "KR  hs mirror.zzunipark.com/kali"
    "KR  hs mirror2.keiminem.com/kali"
    "KR  hs mirror2.krfoss.org/kali"
    "KR  hs mirror5.krfoss.org/kali"
    "ES  hs mirror.es.cdn-perfprod.com/kali"
    "ES  hs mirror.raiolanetworks.com/kali"
    "SE  hs mirror.accum.se/mirror/kali.org/kali"
    "CH  hs kalimirror.velden.media/kali"
    "CH  hs mirror.init7.net/kali"
    "TW  hs free.nchc.org.tw/kali"
    "TW  hs kali.cs.nycu.edu.tw/kali"
    "TW  hs mirror.twds.com.tw/kali"
    "TH  hs mirror.kku.ac.th/kali"
    "GB  hs mirror.vinehost.net/kali"
    "US  hs kali.darklab.sh/kali"
    "US  hs mirror.math.princeton.edu/pub/kali"
    "US  hs mirror.us.cdn-perfprod.com/kali"
    "US  hs mirrors.ocf.berkeley.edu/kali"
    "US  hs us.mirror.ionos.com/linux/distributions/kali/kali"
)

# Settings from the command line
ACTION=""
ACTION_ARG=""
OPT_PROTO=""         # http or https; empty keeps the scheme the sources use
OPT_YES=0
OPT_UPDATE=1
OPT_COLOR=auto
OPT_CANDY=1

# State
WORK=""
CURL=""              # the curl in use
CURL_W_STDERR=0      # 1 when curl can write -w output to stderr (7.63+)
CRITICAL=0
INTERRUPTED=0
BACKUP_DIR=""
CREATE_DEFAULT=0
declare -a M_CC=() M_PROTO=() M_PATH=() M_HOST=()
declare -a E_FILE=() E_FMT=() E_STATE=() E_TYPES=() E_URI=() E_SUITE=() E_SB=()
declare -a SRC_FILES=() LEGACY=() KR_FILES=() RANKED=()
declare -a LINEBUF=()
declare -a P_PID=() P_START=() R_STATE=() R_MS=() R_EPOCH=() R_WHY=() R_BPS=() R_TRY=()

# ------------------------------------------------------------------ output

setup_output() {
    IS_TTY=0
    if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ]; then IS_TTY=1; fi
    USE_COLOR=$IS_TTY
    if [ -n "${NO_COLOR:-}" ] || [ "$OPT_COLOR" = never ]; then USE_COLOR=0; fi
    setup_colors
    COLS=$(tput cols 2>/dev/null)
    case $COLS in ''|*[!0-9]*) COLS=${COLUMNS:-80} ;; esac
    case $COLS in ''|*[!0-9]*) COLS=80 ;; esac
    # Redrawing a line only works when it fits the terminal.
    if [ "$COLS" -lt 60 ]; then IS_TTY=0; COLS=80; fi
    [ "$COLS" -gt 100 ] && COLS=100
    # A pacman sync line: " name size rate time [bar] pct"
    NAME_W=26
    BAR_W=$((COLS - 1 - NAME_W - 37))
    [ "$BAR_W" -lt 8 ] && BAR_W=8
    LABEL_W=$((NAME_W + 29))
}

# Colors follow pacman: bold blue "::" and "->", bold yellow warnings, bold
# red errors, magenta like pacman's repository names, cyan like its
# [installed] tag. 256-color terminals get finer shades; the others get the
# basic 16 colors, chosen to read well on dark and light backgrounds.
colors256() {
    case ${COLORTERM:-} in truecolor|24bit) return 0 ;; esac
    case ${TERM:-} in *256color*|*-direct) return 0 ;; esac
    [ "$(tput colors 2>/dev/null || echo 8)" -ge 256 ] 2>/dev/null
}

setup_colors() {
    C_RESET=""; C_BOLD=""; C_BLUE=""; C_GREEN=""; C_YELLOW=""; C_RED=""
    C_CYAN=""; C_MAGENTA=""; C_DIM=""; C_PAC=""; C_DOT=""; C_DONE=""
    C_FAST=""; C_MID=""; C_SLOW=""; C_SHADOW=""; C_DASH=""; C_DASH_SHADOW=""
    BANNER_GRAD=("" "" "" "" "" "")
    [ "$USE_COLOR" = 1 ] || return 0
    C_RESET=$'\033[0m'; C_BOLD=$'\033[0;1m'
    C_BLUE=$'\033[1;34m'; C_GREEN=$'\033[1;32m'; C_YELLOW=$'\033[1;33m'
    C_RED=$'\033[1;31m'; C_CYAN=$'\033[1;36m'; C_MAGENTA=$'\033[1;35m'
    C_FAST=$'\033[0;32m'; C_MID=$'\033[0;33m'; C_SLOW=$'\033[0;31m'
    C_DONE=$'\033[0;32m'
    C_DASH=$'\033[1;31m'; C_DASH_SHADOW=$'\033[0;31m'
    if colors256; then
        C_DIM=$'\033[38;5;244m'; C_DOT=$'\033[38;5;250m'; C_PAC=$'\033[1;38;5;220m'
        C_SHADOW=$'\033[38;5;25m'
        BANNER_GRAD=($'\033[38;5;27m' $'\033[38;5;33m' $'\033[38;5;39m'
            $'\033[38;5;45m' $'\033[38;5;51m' $'\033[38;5;51m')
    else
        C_DIM=$'\033[0;90m'; C_DOT=$'\033[0;37m'; C_PAC=$'\033[1;93m'
        C_SHADOW=$'\033[0;34m'
        BANNER_GRAD=($'\033[1;94m' $'\033[1;94m' $'\033[1;94m'
            $'\033[1;96m' $'\033[1;96m' $'\033[1;96m')
    fi
}

msg()   { printf '%s::%s%s %s%s\n' "$C_BLUE" "$C_RESET" "$C_BOLD" "$*" "$C_RESET"; }
info()  { printf ' %s->%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
warn()  { clear_line; printf '%swarning:%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
error() { clear_line; printf '%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()   { error "$*"; exit 1; }

clear_line() {
    if [ "$IS_TTY" = 1 ]; then printf '\r\033[K'; fi
}

hide_cursor() {
    if [ "$IS_TTY" = 1 ]; then printf '\033[?25l'; fi
}

show_cursor() {
    if [ "$IS_TTY" = 1 ]; then printf '\033[?25h'; fi
}

# emit <final> <text>: a terminal gets the line redrawn in place; other
# outputs only get final lines.
emit() {
    if [ "$IS_TTY" = 1 ]; then
        printf '\r\033[K%s' "$2"
        if [ "$1" = 1 ]; then printf '\n'; fi
    elif [ "$1" = 1 ]; then
        printf '%s\n' "$2"
    fi
}

# fit <var> <text> <width>: pad or cut text to width
fit() {
    local _fit_s=$2 _fit_w=$3
    if [ "${#_fit_s}" -gt "$_fit_w" ]; then _fit_s="${_fit_s:0:$((_fit_w - 3))}..."; fi
    printf -v "$1" '%-*s' "$_fit_w" "$_fit_s"
}

# make_bar <percent> <tick>: pacman's progress bar in BAR. With candy on
# (pacman's ILoveCandy) Pac-Man eats the dots. A percent of -1 makes him
# walk across forever, for work of unknown length.
make_bar() {
    local pct=$1 tick=$2 w=$BAR_W fill i mouth=C trail="" rest=""
    if [ "$pct" -lt 0 ]; then
        fill=$((tick % w))
    else
        [ "$pct" -gt 100 ] && pct=100
        fill=$((pct * w / 100))
    fi
    # Each part is colored as a whole, so fonts with ligatures (FiraCode,
    # Kali's default) still join the trail into one line.
    if [ "$OPT_CANDY" = 1 ]; then
        [ $((tick % 2)) -eq 1 ] && mouth=c
        for ((i = 0; i < fill; i++)); do trail+="-"; done
        for ((i = fill + 1; i < w; i++)); do
            if [ $(((w - i) % 3)) -eq 0 ]; then rest+="o"; else rest+=" "; fi
        done
        if [ "$fill" -ge "$w" ]; then BAR="${C_DONE}${trail}${C_RESET}"
        else BAR="${trail}${C_PAC}${mouth}${C_RESET}${C_DOT}${rest}${C_RESET}"
        fi
    else
        for ((i = 0; i < fill; i++)); do trail+="#"; done
        for ((i = fill; i < w; i++)); do rest+="-"; done
        if [ "$fill" -ge "$w" ]; then BAR="${C_DONE}${trail}${C_RESET}"
        else BAR="${trail}${C_DIM}${rest}${C_RESET}"
        fi
    fi
}

# fmt_size <bytes>: "4.0 MiB" in FMT
fmt_size() {
    local b=$1 x u=0 units=(B KiB MiB GiB)
    x=$((b * 10))
    while [ "$x" -ge 10240 ] && [ "$u" -lt 3 ]; do x=$((x / 1024)); u=$((u + 1)); done
    if [ "$u" -eq 0 ]; then FMT="$b B"; else FMT="$((x / 10)).$((x % 10)) ${units[u]}"; fi
}

# fmt_age <seconds>: "2d 4h" in FMT
fmt_age() {
    local s=$1
    if [ "$s" -ge 86400 ]; then FMT="$((s / 86400))d $((s % 86400 / 3600))h"
    elif [ "$s" -ge 3600 ]; then FMT="$((s / 3600))h $((s % 3600 / 60))m"
    else FMT="$((s / 60))m"
    fi
}

# to_ms <seconds as printed by curl>: milliseconds in TO_MS
to_ms() {
    local t=${1/,/.} s f=0
    s=${t%%.*}
    case $t in *.*) f=${t#*.}000; f=${f:0:3} ;; esac
    case $s in ''|*[!0-9]*) s=0 ;; esac
    case $f in *[!0-9]*) f=0 ;; esac
    TO_MS=$((10#$s * 1000 + 10#$f))
}

now_ms() {
    local n
    n=$(date +%s%N)
    NOW_MS=$((n / 1000000))
}

# step_line <n> <total> <label> <ok|fail|run> [tick]: "(1/3) label [bar] 100%"
step_line() {
    local label
    printf -v label '(%d/%d) %s' "$1" "$2" "$3"
    fit label "$label" "$LABEL_W"
    case $4 in
        ok)   make_bar 100 0; emit 1 "$label [$BAR] 100%" ;;
        fail) emit 1 "$label ${C_RED}failed${C_RESET}" ;;
        run)  make_bar -1 "${5:-0}"; emit 0 "$label [$BAR]" ;;
    esac
}

# ask_yn <question> [Y|N]: true for yes; --yes takes the default
ask_yn() {
    local q=$1 def=${2:-Y} hint="[Y/n]" ans
    [ "$def" = N ] && hint="[y/N]"
    if [ "$OPT_YES" = 1 ]; then
        printf '%s::%s%s %s %s%s\n' "$C_BLUE" "$C_RESET" "$C_BOLD" "$q" "$hint" "$C_RESET"
        [ "$def" = Y ]
        return
    fi
    while :; do
        printf '%s::%s%s %s %s%s ' "$C_BLUE" "$C_RESET" "$C_BOLD" "$q" "$hint" "$C_RESET"
        if ! read -r ans; then echo; ans=""; fi
        case $ans in
            [yY]|[yY][eE][sS]) return 0 ;;
            [nN]|[nN][oO]) return 1 ;;
            '') [ "$def" = Y ]; return ;;
        esac
    done
}

# ask_number <max> <default>: a number from 0 (cancel) to max in ANSWER
ask_number() {
    local max=$1 def=$2 ans
    if [ "$OPT_YES" = 1 ]; then ANSWER=$def; return 0; fi
    while :; do
        printf '%s::%s%s Enter a number (default=%s, 0 to cancel):%s ' \
            "$C_BLUE" "$C_RESET" "$C_BOLD" "$def" "$C_RESET"
        if ! read -r ans; then echo; ANSWER=0; return 0; fi
        case $ans in
            '') ANSWER=$def; return 0 ;;
            q|Q) ANSWER=0; return 0 ;;
            *[!0-9]*) ;;
            *)
                if [ $((10#$ans)) -le "$max" ]; then ANSWER=$((10#$ans)); return 0; fi
                ;;
        esac
        error "invalid number: $ans (use 0 to $max)"
    done
}

# The banner: "M-SWITCH" in the figlet font ANSI Shadow, the 3D version of
# the font M-Switch 1.x used. It is cut in three parts: M, the dash (red, as
# in 1.x) and SWITCH.
BANNER_M=(
    "███╗   ███╗"
    "████╗ ████║"
    "██╔████╔██║"
    "██║╚██╔╝██║"
    "██║ ╚═╝ ██║"
    "╚═╝     ╚═╝"
)
BANNER_DASH=(
    "      "
    "      "
    "█████╗"
    "╚════╝"
    "      "
    "      "
)
BANNER_REST=(
    "███████╗██╗    ██╗██╗████████╗ ██████╗██╗  ██╗"
    "██╔════╝██║    ██║██║╚══██╔══╝██╔════╝██║  ██║"
    "███████╗██║ █╗ ██║██║   ██║   ██║     ███████║"
    "╚════██║██║███╗██║██║   ██║   ██║     ██╔══██║"
    "███████║╚███╔███╔╝██║   ██║   ╚██████╗██║  ██║"
    "╚══════╝ ╚══╝╚══╝ ╚═╝   ╚═╝    ╚═════╝╚═╝  ╚═╝"
)

# paint <text> <block color> <shadow color>: colors the blocks and the
# shadow lines of a banner row. sed matches whole UTF-8 sequences, so this
# works in any locale.
paint() {
    if [ "$USE_COLOR" != 1 ]; then printf '%s' "$1"; return; fi
    printf '%s' "$1" | sed -e "s/\(╗\|╔\|═\|╝\|║\|╚\)\{1,\}/$3&$C_RESET/g" \
        -e "s/\(█\)\{1,\}/$2&$C_RESET/g"
}

banner() {
    local i
    for i in 0 1 2 3 4 5; do
        printf '%s%s%s\n' "$(paint "${BANNER_M[i]}" "${BANNER_GRAD[i]}" "$C_SHADOW")" \
            "$(paint "${BANNER_DASH[i]}" "$C_DASH" "$C_DASH_SHADOW")" \
            "$(paint "${BANNER_REST[i]}" "${BANNER_GRAD[i]}" "$C_SHADOW")"
    done
    printf ' %sKali Linux mirror switcher%s  %sv%s%s\n' "$C_BOLD" "$C_RESET" "$C_GREEN" "$VERSION" "$C_RESET"
}

usage() {
    cat <<EOF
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
  -j, --jobs <n>        mirrors to test at once (default: $JOBS)
  -y, --yes, --noconfirm
                        answer every question with its default
      --no-update       do not run apt-get update after a change
      --no-color        no colors (NO_COLOR is honored too)
      --no-candy        plain progress bars, no Pac-Man
  -h, --help            show this help
  -V, --version         show the version
EOF
}

# ------------------------------------------------------------------ system

on_exit() {
    show_cursor
    if [ -n "$WORK" ] && [ -d "$WORK" ]; then rm -rf "$WORK"; fi
}

on_interrupt() {
    # Never leave a half written sources file behind.
    if [ "$CRITICAL" = 1 ]; then INTERRUPTED=1; return; fi
    local p
    for p in $(jobs -p); do kill "$p" 2>/dev/null; done
    clear_line
    printf '\n'
    error "interrupted"
    exit 130
}

os_field() {
    sed -n "s/^$1=//p" /etc/os-release 2>/dev/null | head -n 1 | sed -e 's/^"//' -e 's/"$//'
}

detect_system() {
    OS_ID=""; OS_LIKE=""; OS_NAME="unknown system"; OS_VER=""
    if [ -r /etc/os-release ]; then
        OS_ID=$(os_field ID); OS_LIKE=$(os_field ID_LIKE)
        OS_NAME=$(os_field PRETTY_NAME); OS_VER=$(os_field VERSION_ID)
    fi
    ARCH=$(dpkg --print-architecture 2>/dev/null) || ARCH=$(uname -m)
    APT_VER=$(apt-get --version 2>/dev/null | awk 'NR == 1 { print $2 }')
    APT_HTTPS=0
    [ -e /usr/lib/apt/methods/https ] && APT_HTTPS=1
}

require_kali() {
    case " $OS_ID $OS_LIKE " in *" kali "*) return 0 ;; esac
    # Very old or derived systems: accept them when apt already uses Kali.
    if [ "${#E_URI[@]}" -gt 0 ]; then
        warn "this does not identify as Kali ($OS_NAME), but apt uses Kali repositories"
        return 0
    fi
    die "M-Switch only runs on Kali Linux (this is $OS_NAME)."
}

require_root() {
    [ "$EUID" -eq 0 ] || die "this needs root. Run it again with sudo."
}

need_curl() {
    ensure_curl && return 0
    error "curl is missing and M-Switch could not get its own copy ($CURL_WHY)."
    info "Install it with: apt-get install curl"
    case $ARCH in
        amd64|arm64) info "or put bin/curl-$ARCH from $REPO_URL in a bin folder next to m-switch.sh" ;;
    esac
    exit 1
}

sha256_is() {
    [ "$(sha256sum "$1" 2>/dev/null | awk '{ print $1 }')" = "$2" ]
}

# use_curl <path>: takes this curl if it runs, and learns what it supports
use_curl() {
    local v major minor
    "$1" --version >/dev/null 2>&1 || return 1
    CURL=$1
    v=$("$CURL" --version 2>/dev/null | awk 'NR == 1 { print $2 }')
    major=${v%%.*}; minor=${v#*.}; minor=${minor%%.*}
    case $major$minor in *[!0-9]*|'') major=0; minor=0 ;; esac
    CURL_W_STDERR=0
    if [ "$major" -gt 7 ] || { [ "$major" -eq 7 ] && [ "$minor" -ge 63 ]; }; then CURL_W_STDERR=1; fi
    return 0
}

# download_file <url> <file> <sha256>: fetches a file with wget or apt's own
# downloader. TLS is checked when it can be (systems without CA
# certificates cannot); the pinned SHA-256 is always checked.
download_file() {
    local url=$1 out=$2 sha=$3 helper=/usr/lib/apt/apt-helper
    if command -v wget >/dev/null 2>&1; then
        rm -f "$out"
        if wget -q -T 30 -O "$out" "$url" 2>/dev/null && sha256_is "$out" "$sha"; then DL_TOOL=wget; return 0; fi
        rm -f "$out"
        if wget -q -T 30 --no-check-certificate -O "$out" "$url" 2>/dev/null && sha256_is "$out" "$sha"; then DL_TOOL=wget; return 0; fi
    fi
    if [ -x "$helper" ]; then
        rm -f "$out"
        if "$helper" download-file "$url" "$out" "SHA256:$sha" >/dev/null 2>&1 && sha256_is "$out" "$sha"; then
            DL_TOOL=apt-helper; return 0
        fi
        rm -f "$out"
        if "$helper" -o Acquire::https::Verify-Peer=false -o Acquire::https::Verify-Host=false \
            download-file "$url" "$out" "SHA256:$sha" >/dev/null 2>&1 && sha256_is "$out" "$sha"; then
            DL_TOOL=apt-helper; return 0
        fi
    fi
    rm -f "$out"
    return 1
}

# ensure_curl: sets CURL. The system curl comes first. Without one, the
# static curl from this repository is used: from the bin folder next to the
# script (a cloned repository), from the cache of an earlier run, or
# downloaded. Every copy must match its pinned SHA-256 before it runs.
ensure_curl() {
    local sha="" dir f tmp
    [ -n "$CURL" ] && return 0
    if command -v curl >/dev/null 2>&1 && use_curl "$(command -v curl)"; then return 0; fi
    case $ARCH in
        amd64) sha=$CURL_SHA256_AMD64 ;;
        arm64) sha=$CURL_SHA256_ARM64 ;;
        *) CURL_WHY="the bundled curl is for amd64 and arm64, this is $ARCH"; return 1 ;;
    esac
    case ${BASH_SOURCE[0]} in */*) dir=${BASH_SOURCE[0]%/*} ;; *) dir=. ;; esac
    for f in "$dir/bin/curl-$ARCH" "$CURL_CACHE/curl-$ARCH"; do
        [ -f "$f" ] && sha256_is "$f" "$sha" || continue
        # Run a copy: the original may sit on a noexec mount or lack +x.
        tmp="$WORK/curl-$ARCH"
        cp "$f" "$tmp" && chmod 755 "$tmp" && use_curl "$tmp" && return 0
    done
    msg "curl is not installed: getting M-Switch's copy (curl $CURL_BUNDLE_VERSION, $ARCH)..."
    tmp="$WORK/curl-$ARCH"
    if ! download_file "$CURL_BUNDLE_URL/curl-$ARCH" "$tmp" "$sha"; then
        CURL_WHY="the download failed or did not match its SHA-256"
        command -v wget >/dev/null 2>&1 || [ -x /usr/lib/apt/apt-helper ] ||
            CURL_WHY="there is neither wget nor apt-helper to download it with"
        return 1
    fi
    chmod 755 "$tmp"
    if ! use_curl "$tmp"; then
        CURL_WHY="the bundled curl does not run here"
        return 1
    fi
    info "downloaded with $DL_TOOL, SHA-256 matches curl $CURL_BUNDLE_VERSION from github.com/stunnel/static-curl"
    if [ "$EUID" -eq 0 ] && mkdir -p "$CURL_CACHE" 2>/dev/null && cp "$tmp" "$CURL_CACHE/curl-$ARCH" 2>/dev/null; then
        info "kept in $CURL_CACHE for the next run"
    fi
    return 0
}

# ------------------------------------------------------------------ mirrors

load_mirrors() {
    local e cc pr pa
    M_CC=(); M_PROTO=(); M_PATH=(); M_HOST=()
    for e in "${MIRRORS[@]}"; do
        read -r cc pr pa <<< "$e"
        M_CC+=("$cc"); M_PROTO+=("$pr"); M_PATH+=("$pa"); M_HOST+=("${pa%%/*}")
    done
}

# mirror_base <index>: the mirror's base URL in BASE. Mirrors without https
# stay on http.
mirror_base() {
    local p=$PROTO
    [ "${M_PROTO[$1]}" = h ] && p=http
    BASE="$p://${M_PATH[$1]}"
}

# norm_uri <uri>: host/path without scheme and trailing slash
norm_uri() {
    local u=${1#*://}
    printf '%s' "${u%/}"
}

is_current() {
    [ -n "$CUR_URI" ] && [ "$(norm_uri "$CUR_URI")" = "${M_PATH[$1]}" ]
}

# find_mirror <text>: index of a mirror by list number, host or host/path
find_mirror() {
    local q=$1 i
    FOUND=-1
    case $q in
        *[!0-9]*) ;;
        '') return 1 ;;
        *)
            if [ $((10#$q)) -ge 1 ] && [ $((10#$q)) -le "${#M_PATH[@]}" ]; then
                FOUND=$((10#$q - 1)); return 0
            fi
            return 1
            ;;
    esac
    q=$(norm_uri "$q")
    for i in "${!M_PATH[@]}"; do
        if [ "${M_PATH[i]}" = "$q" ] || [ "${M_HOST[i]}" = "$q" ]; then FOUND=$i; return 0; fi
    done
    return 1
}

# add_custom_mirror <url>: adds a mirror that is not in the list, for tests
add_custom_mirror() {
    local u=${1%/} p
    p=${u#*://}
    M_CC+=("--"); M_PROTO+=("hs"); M_PATH+=("$p"); M_HOST+=("${p%%/*}")
    FOUND=$((${#M_PATH[@]} - 1))
}

# ------------------------------------------------------------------ sources

# One-line format: [#] deb[-src] [options] URI suite components
LIST_RE='^([[:space:]]*(#[[:space:]]*)?deb(-src)?[[:space:]]+(\[[^]]*\][[:space:]]+)?)(https?://[^[:space:]]+)([[:space:]]+([^[:space:]]+).*)$'
SIGNED_BY_RE='signed-by=([^][:space:]]+)'

# Lists the Kali stanzas of a deb822 file as: kali|state|types|uri|suite|signed-by
AWK_DEB822_SCAN='
function flush(   n, i, s, u, ks, st) {
    if (uris != "" && suites != "") {
        n = split(suites, s, /[ \t]+/); ks = ""
        for (i = 1; i <= n; i++) if (s[i] ~ /^kali-/) { ks = s[i]; break }
        split(uris, u, /[ \t]+/)
        st = (enabled ~ /^(no|false|0)$/) ? "off" : "on"
        if (ks != "" && u[1] ~ /^https?:\/\//) print "kali|" st "|" types "|" u[1] "|" ks "|" sb
        else if (ks == "" && uris ~ /kali/) print "legacy|" st "|" types "|" u[1] "|" s[1] "|"
    }
    types = ""; uris = ""; suites = ""; enabled = ""; sb = ""; last = ""
}
/^[ \t]*$/ { flush(); next }
/^#/ { next }
/^[ \t]/ { if (last == "uris") { v = $0; sub(/^[ \t]+/, "", v); uris = uris " " v }; next }
{
    key = $0; sub(/:.*/, "", key); key = tolower(key)
    val = $0; sub(/^[^:]*:[ \t]*/, "", val); sub(/[ \t]+$/, "", val)
    last = key
    if (key == "types") types = val
    else if (key == "uris") uris = val
    else if (key == "suites") suites = val
    else if (key == "enabled") enabled = tolower(val)
    else if (key == "signed-by") sb = val
}
END { flush() }
'

# Rewrites the URIs of the Kali stanzas of a deb822 file to newuri.
AWK_DEB822_REWRITE='
function flush(   i, j, n, s, l, k, v, u, iskali, skip) {
    iskali = 0
    for (i = 1; i <= nb; i++) {
        l = buf[i]
        if (l ~ /^[ \t#]/) continue
        k = l; sub(/:.*/, "", k)
        if (tolower(k) == "suites") {
            v = l; sub(/^[^:]*:/, "", v); n = split(v, s, /[ \t]+/)
            for (j = 1; j <= n; j++) if (s[j] ~ /^kali-/) iskali = 1
        }
    }
    skip = 0
    for (i = 1; i <= nb; i++) {
        l = buf[i]
        if (skip && l ~ /^[ \t]/) continue
        skip = 0
        if (iskali && l !~ /^[ \t#]/) {
            k = l; sub(/:.*/, "", k)
            if (tolower(k) == "uris") {
                v = l; sub(/^[^:]*:[ \t]*/, "", v); split(v, u, /[ \t]+/)
                if (u[1] ~ /^https?:\/\//) {
                    match(l, /^[^:]*:[ \t]*/)
                    print substr(l, 1, RLENGTH) newuri ((u[1] ~ /\/$/) ? "/" : "")
                    skip = 1
                    continue
                }
            }
        }
        print l
    }
    nb = 0
}
/^[ \t]*$/ { flush(); print; next }
{ buf[++nb] = $0 }
END { flush() }
'

add_entry() {
    E_FILE+=("$1"); E_FMT+=("$2"); E_STATE+=("$3"); E_TYPES+=("$4")
    E_URI+=("$5"); E_SUITE+=("$6"); E_SB+=("$7")
}

scan_list_file() {
    local f=$1 line prefix uri suite state types opts sb
    while IFS= read -r line || [ -n "$line" ]; do
        [[ $line =~ $LIST_RE ]] || continue
        prefix=${BASH_REMATCH[1]}; uri=${BASH_REMATCH[5]}; suite=${BASH_REMATCH[7]}
        state=on; [ -n "${BASH_REMATCH[2]}" ] && state=off
        types=deb${BASH_REMATCH[3]}; opts=${BASH_REMATCH[4]}
        case $suite in
            kali-*) ;;
            *)
                case $uri in *kali*) [ "$state" = on ] && LEGACY+=("$suite ($uri)") ;; esac
                continue
                ;;
        esac
        sb=""
        if [[ $opts =~ $SIGNED_BY_RE ]]; then sb=${BASH_REMATCH[1]}; fi
        add_entry "$f" list "$state" "$types" "$uri" "$suite" "$sb"
    done < "$f"
    : "$prefix"
}

scan_deb822_file() {
    local f=$1 kind state types uri suite sb
    while IFS='|' read -r kind state types uri suite sb; do
        case $kind in
            kali) add_entry "$f" deb822 "$state" "$types" "$uri" "$suite" "$sb" ;;
            legacy) [ "$state" = on ] && LEGACY+=("$suite ($uri)") ;;
        esac
    done < <(awk "$AWK_DEB822_SCAN" "$f")
}

# Finds every Kali entry in the apt sources, in both formats.
scan_sources() {
    local f
    E_FILE=(); E_FMT=(); E_STATE=(); E_TYPES=(); E_URI=(); E_SUITE=(); E_SB=()
    SRC_FILES=(); LEGACY=()
    for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list; do
        [ -f "$f" ] || continue
        SRC_FILES+=("$f"); scan_list_file "$f"
    done
    for f in /etc/apt/sources.list.d/*.sources; do
        [ -f "$f" ] || continue
        SRC_FILES+=("$f"); scan_deb822_file "$f"
    done
}

# The mirror in use is the first enabled "deb" entry.
pick_current() {
    local i
    CUR_URI=""; SUITE=kali-rolling
    for i in "${!E_URI[@]}"; do
        if [ "${E_STATE[i]}" = on ] && [[ " ${E_TYPES[i]} " == *" deb "* ]]; then
            CUR_URI=${E_URI[i]}; SUITE=${E_SUITE[i]}; return
        fi
    done
    if [ "${#E_URI[@]}" -gt 0 ]; then CUR_URI=${E_URI[0]}; SUITE=${E_SUITE[0]}; fi
}

resolve_proto() {
    PROTO=$OPT_PROTO
    if [ -z "$PROTO" ]; then
        case $CUR_URI in https://*) PROTO=https ;; *) PROTO=http ;; esac
    fi
    if [ "$PROTO" = https ] && [ "$APT_HTTPS" = 0 ]; then
        warn "apt here cannot use https (install apt-transport-https), staying on http"
        PROTO=http; OPT_PROTO=""
    fi
}

refresh() {
    scan_sources
    pick_current
    resolve_proto
}

# Files that hold Kali entries, each once, and their format
kali_files() {
    local i seen=" "
    K_FILES=(); K_FMTS=()
    for i in "${!E_FILE[@]}"; do
        case $seen in *" ${E_FILE[i]} "*) continue ;; esac
        seen+="${E_FILE[i]} "
        K_FILES+=("${E_FILE[i]}"); K_FMTS+=("${E_FMT[i]}")
    done
}


# mirror_label <uri> [color]: the URI, noting Kali's redirector
mirror_label() {
    local u=$1 c=${2:-} h
    [ -n "$u" ] || { printf 'none'; return; }
    h=${u#*://}; h=${h%%/*}
    printf '%s%s%s' "$c" "$u" "$C_RESET"
    if [ "$h" = "${OFFICIAL_MIRROR%%/*}" ]; then printf ' %s(official redirector)%s' "$C_DIM" "$C_RESET"; fi
}

# rewrite_list_file <file> <new base>: the file with its Kali URIs replaced
rewrite_list_file() {
    local line uri
    while IFS= read -r line || [ -n "$line" ]; do
        if [[ $line =~ $LIST_RE ]] && [[ ${BASH_REMATCH[7]} == kali-* ]]; then
            uri=${BASH_REMATCH[5]}
            if [[ $uri == */ ]]; then
                printf '%s%s/%s\n' "${BASH_REMATCH[1]}" "$2" "${BASH_REMATCH[6]}"
            else
                printf '%s%s%s\n' "${BASH_REMATCH[1]}" "$2" "${BASH_REMATCH[6]}"
            fi
        else
            printf '%s\n' "$line"
        fi
    done < "$1"
}

# Writes the default Kali repository pointing at the new mirror.
create_default_source() {
    local new=$1 f major=${APT_VER%%.*}
    case $major in ''|*[!0-9]*) major=0 ;; esac
    if [ "$major" -ge 3 ]; then
        f=/etc/apt/sources.list.d/kali.sources
        {
            printf 'Types: deb\nURIs: %s/\nSuites: kali-rolling\n' "$new"
            printf 'Components: main contrib non-free non-free-firmware\n'
            [ -e "$KEYRING_FILE" ] && printf 'Signed-By: %s\n' "$KEYRING_FILE"
        } > "$f" || return 1
        printf '%s\n' "$f" >> "$BACKUP_DIR/created"
    else
        f=/etc/apt/sources.list
        [ -e "$f" ] || printf '%s\n' "$f" >> "$BACKUP_DIR/created"
        printf 'deb %s kali-rolling main contrib non-free non-free-firmware\n' "$new" >> "$f" || return 1
    fi
}

# write_sources <new base>: points every Kali entry at the new mirror
write_sources() {
    local new=$1 i f out rc=0
    if [ "$CREATE_DEFAULT" = 1 ]; then
        CRITICAL=1
        create_default_source "$new" || rc=1
        CRITICAL=0
        [ "$INTERRUPTED" = 1 ] && exit 130
        return $rc
    fi
    kali_files
    for i in "${!K_FILES[@]}"; do
        f=${K_FILES[i]}; out="$WORK/new.$i"
        if [ "${K_FMTS[i]}" = deb822 ]; then
            awk -v newuri="$new" "$AWK_DEB822_REWRITE" "$f" > "$out" || return 1
        else
            rewrite_list_file "$f" "$new" > "$out" || return 1
        fi
    done
    CRITICAL=1
    for i in "${!K_FILES[@]}"; do
        f=${K_FILES[i]}
        cmp -s "$f" "$WORK/new.$i" && continue
        cat "$WORK/new.$i" > "$f" || { rc=1; break; }
    done
    CRITICAL=0
    [ "$INTERRUPTED" = 1 ] && exit 130
    return $rc
}

# ------------------------------------------------------------------ backups

# make_backup: copies every apt source file to a new folder in BACKUP_DIR
make_backup() {
    local stamp d n=1 f
    stamp=$(date +%Y%m%d-%H%M%S)
    d="$BACKUP_ROOT/$stamp"
    while [ -e "$d" ]; do d="$BACKUP_ROOT/$stamp-$n"; n=$((n + 1)); done
    mkdir -p "$d/files" || return 1
    : > "$d/list"
    for f in "${SRC_FILES[@]}"; do
        mkdir -p "$d/files${f%/*}" && cp -p "$f" "$d/files$f" || return 1
        printf '%s\n' "$f" >> "$d/list"
    done
    printf '%s\n' "${CUR_URI:-none}" > "$d/mirror"
    BACKUP_DIR=$d
    prune_backups
}

prune_backups() {
    local -a all=()
    local i
    mapfile -t all < <(ls -1d "$BACKUP_ROOT"/[0-9]*/ 2>/dev/null | sort -r)
    for ((i = BACKUP_KEEP; i < ${#all[@]}; i++)); do
        case ${all[i]} in "$BACKUP_ROOT"/[0-9]*) rm -rf -- "${all[i]}" ;; esac
    done
}

# restore_dir <backup folder>: puts the backed up files back
restore_dir() {
    local d=$1 f
    CRITICAL=1
    if [ -f "$d/created" ]; then
        while IFS= read -r f; do [ -n "$f" ] && rm -f -- "$f"; done < "$d/created"
    fi
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        mkdir -p "${f%/*}" && cat "$d/files$f" > "$f"
    done < "$d/list"
    CRITICAL=0
    [ "$INTERRUPTED" = 1 ] && exit 130
    return 0
}

# Backups, newest first, in B_PATH and B_LABEL
list_backups() {
    local d stamp n when
    B_PATH=(); B_LABEL=()
    while IFS= read -r d; do
        d=${d%/}
        [ -f "$d/list" ] || continue
        stamp=${d##*/}
        when="${stamp:0:4}-${stamp:4:2}-${stamp:6:2} ${stamp:9:2}:${stamp:11:2}:${stamp:13:2}"
        n=$(grep -c . "$d/list")
        B_PATH+=("$d")
        if [ "$n" -eq 1 ]; then n="1 file"; else n="$n files"; fi
        B_LABEL+=("$when  $(head -n 1 "$d/mirror" 2>/dev/null)  ($n)")
    done < <(ls -1d "$BACKUP_ROOT"/[0-9]*/ 2>/dev/null | sort -r)
    if [ -f "$LEGACY_BACKUP" ]; then
        B_PATH+=("legacy"); B_LABEL+=("$LEGACY_BACKUP (made by M-Switch 1.x)")
    fi
}

# ------------------------------------------------------------------ ranking

curl_reason() {
    case $1 in
        6) echo "could not resolve host" ;;
        7) echo "could not connect" ;;
        28) echo "timed out" ;;
        35|51|53|54|58|59|60|64|66|77|80|82|83|90|91) echo "TLS or certificate error" ;;
        47) echo "too many redirects" ;;
        52) echo "empty reply" ;;
        55|56) echo "connection reset" ;;
        *) echo "network error (curl $1)" ;;
    esac
}

# probe_start <index>: tests one mirror in the background. One curl, one
# connection, PROBE_SAMPLES requests for the first KiB of InRelease: that
# is enough to see the repository is real and how fresh it is, and the
# small size keeps the parallel tests from slowing each other down. The
# first request pays for DNS, TCP and TLS; the others reuse the connection,
# like apt does. Each result line must reach the file at once, so the
# watchdog in probe_all sees a dead host after one request: curl 7.63+
# writes it to stderr (unbuffered), older curl gets stdbuf (coreutils).
probe_start() {
    local i=$1 url k
    local -a outs=()
    mirror_base "$i"
    url="$BASE/dists/$SUITE/InRelease"
    outs=(-o "$WORK/probe/b.$i" "$url")
    for ((k = 1; k < PROBE_SAMPLES; k++)); do outs+=(-o /dev/null "$url"); done
    local fmt='%{http_code} %{time_pretransfer} %{time_starttransfer} %{time_namelookup}\n'
    if [ "$CURL_W_STDERR" = 1 ]; then
        LC_ALL=C "$CURL" -s -L --max-redirs 3 --connect-timeout "$CONNECT_TIMEOUT" \
            --max-time "$PROBE_DEADLINE" -r 0-1023 -w "%{stderr}$fmt" \
            "${outs[@]}" > /dev/null 2> "$WORK/probe/w.$i" &
    else
        LC_ALL=C "${LINEBUF[@]}" "$CURL" -s -L --max-redirs 3 --connect-timeout "$CONNECT_TIMEOUT" \
            --max-time "$PROBE_DEADLINE" -r 0-1023 -w "$fmt" \
            "${outs[@]}" > "$WORK/probe/w.$i" 2>/dev/null &
    fi
    P_PID[i]=$!
    now_ms; P_START[i]=$NOW_MS
}

# probe_finish <index> <curl status>: reads the answers. The latency is the
# best request: the time from sending it to the first byte back.
probe_finish() {
    local i=$1 rc=$2 code pre st dns n=0 first="" first_pre=0 first_dns=0 best=-1 sample d epoch
    local body="$WORK/probe/b.$i"
    R_STATE[i]=fail; R_MS[i]=0; R_EPOCH[i]=0; R_WHY[i]=""
    while read -r code pre st dns; do
        n=$((n + 1))
        if [ "$n" -eq 1 ]; then first=$code; first_pre=$pre; first_dns=$dns; fi
        case $code in 200|206) ;; *) continue ;; esac
        to_ms "$st"; sample=$TO_MS
        to_ms "$pre"; sample=$((sample - TO_MS))
        if [ "$best" -lt 0 ] || [ "$sample" -lt "$best" ]; then best=$sample; fi
    done < "$WORK/probe/w.$i"
    case $first in
        200|206)
            if ! head -c 64 "$body" 2>/dev/null | grep -q 'BEGIN PGP SIGNED MESSAGE'; then
                R_WHY[i]="not a Kali repository"
            else
                d=$(sed -n 's/^Date: //p' "$body" | head -n 1)
                epoch=$(date -u -d "$d" +%s 2>/dev/null) || epoch=0
                R_STATE[i]=ok; R_EPOCH[i]=${epoch:-0}; R_MS[i]=$best
            fi
            ;;
        404) R_WHY[i]="repository not found (404)" ;;
        '')
            R_WHY[i]="timed out"
            ;;
        000)
            if [ "$rc" -gt 0 ] && [ "$rc" -lt 128 ]; then
                R_WHY[i]=$(curl_reason "$rc")
            else
                # Stopped by the watchdog: tell the cause from the timings.
                to_ms "$first_dns"
                if [ "$TO_MS" -eq 0 ]; then R_WHY[i]="could not resolve host"
                else
                    # Old curl reports no timings for a failed connection,
                    # so use how long the test ran.
                    to_ms "$first_pre"
                    if [ "$TO_MS" -ge $((CONNECT_TIMEOUT * 1000 - 100)) ] ||
                        [ $((NOW_MS - P_START[i])) -ge $((CONNECT_TIMEOUT * 1000 - 100)) ]; then
                        R_WHY[i]="timed out"
                    else
                        R_WHY[i]="could not connect"
                    fi
                fi
            fi
            ;;
        *) R_WHY[i]="HTTP error $first" ;;
    esac
    rm -f "$body" "$WORK/probe/w.$i"
    # Network errors and server errors are often brief: try again. TLS and
    # redirect errors are not, so they fail at once.
    local brief=0
    if [ "${R_STATE[i]}" = fail ] && [ "${R_TRY[i]:-0}" -lt "$PROBE_RETRIES" ]; then
        case $first in
            ''|000)
                case $rc in
                    35|47|51|53|54|58|59|60|64|66|77|80|82|83|90|91) ;;
                    *) brief=1 ;;
                esac
                ;;
            5[0-9][0-9]|429|408) brief=1 ;;
        esac
    fi
    if [ "$brief" = 1 ]; then
        R_TRY[i]=$((${R_TRY[i]:-0} + 1))
        R_STATE[i]=retry
    fi
    return 0
}

# country <code>: the flag (an emoji, 2 cells wide) and the name of a
# mirror's country, in FLAG and COUNTRY
country() {
    case $1 in
        CDN) FLAG="🌐"; COUNTRY="Worldwide CDN" ;;
        AM) FLAG="🇦🇲"; COUNTRY="Armenia" ;;
        AZ) FLAG="🇦🇿"; COUNTRY="Azerbaijan" ;;
        BG) FLAG="🇧🇬"; COUNTRY="Bulgaria" ;;
        CA) FLAG="🇨🇦"; COUNTRY="Canada" ;;
        CL) FLAG="🇨🇱"; COUNTRY="Chile" ;;
        CN) FLAG="🇨🇳"; COUNTRY="China" ;;
        CZ) FLAG="🇨🇿"; COUNTRY="Czechia" ;;
        DK) FLAG="🇩🇰"; COUNTRY="Denmark" ;;
        EC) FLAG="🇪🇨"; COUNTRY="Ecuador" ;;
        EE) FLAG="🇪🇪"; COUNTRY="Estonia" ;;
        FR) FLAG="🇫🇷"; COUNTRY="France" ;;
        DE) FLAG="🇩🇪"; COUNTRY="Germany" ;;
        GR) FLAG="🇬🇷"; COUNTRY="Greece" ;;
        IN) FLAG="🇮🇳"; COUNTRY="India" ;;
        IT) FLAG="🇮🇹"; COUNTRY="Italy" ;;
        JP) FLAG="🇯🇵"; COUNTRY="Japan" ;;
        LV) FLAG="🇱🇻"; COUNTRY="Latvia" ;;
        NL) FLAG="🇳🇱"; COUNTRY="Netherlands" ;;
        NC) FLAG="🇳🇨"; COUNTRY="New Caledonia" ;;
        NZ) FLAG="🇳🇿"; COUNTRY="New Zealand" ;;
        PT) FLAG="🇵🇹"; COUNTRY="Portugal" ;;
        RU) FLAG="🇷🇺"; COUNTRY="Russia" ;;
        RS) FLAG="🇷🇸"; COUNTRY="Serbia" ;;
        SG) FLAG="🇸🇬"; COUNTRY="Singapore" ;;
        ZA) FLAG="🇿🇦"; COUNTRY="South Africa" ;;
        KR) FLAG="🇰🇷"; COUNTRY="South Korea" ;;
        ES) FLAG="🇪🇸"; COUNTRY="Spain" ;;
        SE) FLAG="🇸🇪"; COUNTRY="Sweden" ;;
        CH) FLAG="🇨🇭"; COUNTRY="Switzerland" ;;
        TW) FLAG="🇹🇼"; COUNTRY="Taiwan" ;;
        TH) FLAG="🇹🇭"; COUNTRY="Thailand" ;;
        GB) FLAG="🇬🇧"; COUNTRY="United Kingdom" ;;
        US) FLAG="🇺🇸"; COUNTRY="United States" ;;
        *) FLAG="  "; COUNTRY="custom" ;;
    esac
}

# country_cell <code>: flag and country name padded to CC_W cells, in CELL.
# Padding is counted by hand: the flag takes 2 cells whatever the locale.
CC_W=17
country_cell() {
    country "$1"
    printf -v CELL '%s %s%s%s%*s' "$FLAG" "$C_MAGENTA" "$COUNTRY" "$C_RESET" \
        $((CC_W - 3 - ${#COUNTRY})) ""
}

# country_header <code>: a country heading in the mirror lists
country_header() {
    country "$1"
    printf ' %s %s%s%s\n' "$FLAG" "$C_MAGENTA" "$COUNTRY" "$C_RESET"
}

# lat_color <ms>: green when quick, yellow when fair, red when slow
lat_color() {
    if [ "$1" -le 100 ]; then LAT_C=$C_FAST
    elif [ "$1" -le 250 ]; then LAT_C=$C_MID
    else LAT_C=$C_SLOW
    fi
}

print_probe_row() {
    local i=$1 name status cur=""
    fit name "${M_HOST[i]}" "$NAME_W"
    if [ "${R_STATE[i]}" = ok ]; then
        lat_color "${R_MS[i]}"
        printf -v status '%s%6s ms%s' "$LAT_C" "${R_MS[i]}" "$C_RESET"
    else
        status="${C_RED}${R_WHY[i]}${C_RESET}"
    fi
    is_current "$i" && cur=" ${C_CYAN}[current]${C_RESET}"
    country_cell "${M_CC[i]}"
    clear_line
    printf ' %s%s%s %s %s%s\n' "$C_BOLD" "$name" "$C_RESET" "$CELL" "$status" "$cur"
}

# total_line <done> <total> <tick> <final> <running>: pacman's "Total (n/m)"
# line, kept at the bottom while the tests run
total_line() {
    [ "$IS_TTY" = 1 ] || return 0
    local label extra=""
    printf -v label ' Total (%*d/%d)' "${#2}" "$1" "$2"
    [ "${5:-0}" -gt 0 ] && extra="  $5 testing"
    printf -v label '%s%s%s%s%*s' "$label" "$C_DIM" "$extra" "$C_RESET" \
        $((LABEL_W - ${#label} - ${#extra})) ""
    make_bar $(($1 * 100 / $2)) "$3"
    emit "$4" "$label [$BAR] $(printf '%3d%%' $(($1 * 100 / $2)))"
}

# probe_all <index...>: tests the mirrors, JOBS at a time. A finished test
# frees its slot at once for the next mirror. A watchdog stops any test
# that runs past PROBE_DEADLINE, and mirrors with a network error go back
# in the queue for another try, so each row shows a final result.
probe_all() {
    local -a queue=("$@") running=() still=()
    local total=$# next=0 done=0 i rc first tick=0 deadline=$((PROBE_DEADLINE * 1000 + 500))
    mkdir -p "$WORK/probe"
    for i in "$@"; do R_TRY[i]=0; done
    hide_cursor
    while [ "$done" -lt "$total" ]; do
        while [ "$next" -lt "${#queue[@]}" ] && [ "${#running[@]}" -lt "$JOBS" ]; do
            i=${queue[next]}
            probe_start "$i"
            running+=("$i"); next=$((next + 1))
        done
        now_ms
        still=()
        for i in "${running[@]}"; do
            if kill -0 "${P_PID[i]}" 2>/dev/null; then
                # Stop at once when the first request failed (the other
                # requests would only wait for the same dead host), and
                # stop anything that runs past the deadline.
                first=""
                [ -s "$WORK/probe/w.$i" ] && read -r first _ < "$WORK/probe/w.$i"
                if [ "$first" != 000 ] && [ $((NOW_MS - P_START[i])) -lt "$deadline" ]; then
                    still+=("$i"); continue
                fi
                kill "${P_PID[i]}" 2>/dev/null
            fi
            wait "${P_PID[i]}" 2>/dev/null; rc=$?
            probe_finish "$i" "$rc"
            if [ "${R_STATE[i]}" = retry ]; then queue+=("$i"); continue; fi
            print_probe_row "$i"
            done=$((done + 1))
        done
        running=("${still[@]}")
        if [ "$done" -lt "$total" ]; then
            total_line "$done" "$total" "$tick" 0 "${#running[@]}"
            tick=$((tick + 1))
            sleep 0.1
        fi
    done
    total_line "$done" "$total" "$tick" 1 0
    show_cursor
}

# speed_line <index> <bytes> <ms> <tick> <final> [rate]: a pacman sync line
speed_line() {
    local i=$1 bytes=$2 ms=$3 name size rate pct
    fit name "${M_HOST[i]}" "$NAME_W"
    fmt_size "$bytes"; size=$FMT
    if [ -n "${6:-}" ]; then fmt_size "$6"; rate="$FMT/s"
    elif [ "$ms" -gt 0 ]; then fmt_size $((bytes * 1000 / ms)); rate="$FMT/s"
    else rate="0 B/s"
    fi
    pct=$((bytes * 100 / SPEED_BYTES)); [ "$pct" -gt 100 ] && pct=100
    make_bar "$pct" "$4"
    emit "$5" "$(printf ' %s%s%s %9s %s%11s%s %02d:%02d [%s] %3d%%' "$C_BOLD" "$name" "$C_RESET" \
        "$size" "$C_GREEN" "$rate" "$C_RESET" $((ms / 60000)) $((ms / 1000 % 60)) "$BAR" "$pct")"
}

# speed_test <index>: downloads up to SPEED_BYTES in SPEED_TIMEOUT seconds
# and sets R_BPS. Mirrors are measured one after another, never together:
# parallel downloads share your bandwidth and would all look slower. The
# rate counts from the first byte, as the latency was measured already.
speed_test() {
    local i=$1 f pid rc start size=0 code="" st=0 t=0 tick=0 name xfer
    f="$WORK/speed.$i"
    mirror_base "$i"
    rm -f "$f"
    LC_ALL=C "$CURL" -s -L --max-redirs 3 --connect-timeout "$CONNECT_TIMEOUT" \
        --max-time "$SPEED_TIMEOUT" -r "0-$((SPEED_BYTES - 1))" -o "$f" \
        -w '%{http_code} %{size_download} %{time_starttransfer} %{time_total}' \
        "$BASE/$SPEED_FILE" > "$f.w" 2>/dev/null &
    pid=$!
    now_ms; start=$NOW_MS
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$IS_TTY" = 1 ]; then
            size=$(stat -c %s "$f" 2>/dev/null) || size=0
            now_ms
            speed_line "$i" "${size:-0}" $((NOW_MS - start)) "$tick" 0
        fi
        tick=$((tick + 1))
        sleep 0.1
    done
    wait "$pid"; rc=$?
    read -r code size st t < "$f.w"
    case $size in ''|*[!0-9]*) size=0 ;; esac
    to_ms "$st"; st=$TO_MS
    to_ms "$t"; t=$TO_MS
    xfer=$((t - st))
    rm -f "$f" "$f.w"
    # A timeout still measured a speed if data came in.
    case $code in 200|206) ;; *) size=0 ;; esac
    if { [ "$rc" -eq 0 ] || [ "$rc" -eq 28 ]; } && [ "$size" -gt 0 ] && [ "$xfer" -gt 0 ]; then
        R_BPS[i]=$((size * 1000 / xfer))
        speed_line "$i" "$size" "$t" 0 1 "${R_BPS[i]}"
    else
        R_BPS[i]=0
        fit name "${M_HOST[i]}" "$NAME_W"
        if [ -n "$code" ] && [ "$code" != 000 ] && [ "$rc" -eq 0 ]; then
            emit 1 " $name ${C_RED}speed test failed: HTTP error $code${C_RESET}"
        else
            emit 1 " $name ${C_RED}speed test failed: $(curl_reason "$rc")${C_RESET}"
        fi
    fi
}

# rank: tests every mirror, measures the speed of the fastest few and fills
# RANKED, best first, and SHOWN (how many got a speed test).
rank() {
    local -a idx=() lines=() sorted=() top=()
    local i k newest=0 nok=0 nfail=0 nstale=0 nskip=0 behind e ms
    R_STATE=(); R_MS=(); R_EPOCH=(); R_WHY=(); R_BPS=(); RANKED=(); SHOWN=0
    for i in "${!M_PATH[@]}"; do
        if [ "$PROTO" = https ] && [ "${M_PROTO[i]}" = h ]; then nskip=$((nskip + 1)); continue; fi
        idx+=("$i")
    done
    msg "Testing ${#idx[@]} mirrors for $SUITE over $PROTO ($JOBS at a time, $PROBE_SAMPLES requests each)..."
    probe_all "${idx[@]}"

    for i in "${idx[@]}"; do
        if [ "${R_STATE[i]}" = ok ] && [ "${R_EPOCH[i]}" -gt "$newest" ]; then newest=${R_EPOCH[i]}; fi
    done
    for i in "${idx[@]}"; do
        if [ "${R_STATE[i]}" != ok ]; then nfail=$((nfail + 1)); continue; fi
        e=${R_EPOCH[i]}
        if [ "$e" -gt 0 ] && [ $((newest - e)) -gt "$STALE_SECS" ]; then
            R_STATE[i]=stale; nstale=$((nstale + 1)); continue
        fi
        nok=$((nok + 1))
        lines+=("${R_MS[i]} $i")
    done

    local cf=$C_BOLD cs=$C_BOLD
    [ "$nfail" -gt 0 ] && cf=$C_RED
    [ "$nstale" -gt 0 ] && cs=$C_YELLOW
    msg "${C_GREEN}$nok${C_BOLD} up to date, ${cf}$nfail${C_BOLD} failed, ${cs}$nstale${C_BOLD} out of sync"
    [ "$nskip" -gt 0 ] && info "$nskip mirrors without https were left out"
    for i in "${idx[@]}"; do
        if [ "${R_STATE[i]}" = stale ]; then
            behind=$((newest - R_EPOCH[i])); fmt_age "$behind"
            warn "${M_HOST[i]} is out of sync ($FMT behind), skipping it"
        fi
    done
    if [ "$nok" -eq 0 ]; then
        error "no mirror answered. Check your network connection."
        return 1
    fi

    mapfile -t sorted < <(printf '%s\n' "${lines[@]}" | sort -n -k1,1)
    for ((k = 0; k < ${#sorted[@]} && k < SPEED_TOP; k++)); do top+=("${sorted[k]#* }"); done
    # The mirror in use joins the speed test, to compare against.
    for i in "${idx[@]}"; do
        if [ "${R_STATE[i]}" = ok ] && is_current "$i" && [[ " ${top[*]} " != *" $i "* ]]; then
            top+=("$i")
        fi
    done
    if [ "${#top[@]}" -gt 1 ]; then
        echo
        msg "Measuring download speed, one mirror at a time (up to $((SPEED_BYTES / 1048576)) MiB or ${SPEED_TIMEOUT}s each)..."
        hide_cursor
        for i in "${top[@]}"; do speed_test "$i"; done
        show_cursor
    else
        R_BPS[top[0]]=0
    fi

    # Fastest download first; failed speed tests keep their latency order.
    mapfile -t RANKED < <(
        for i in "${top[@]}"; do
            ms=${R_MS[i]}
            printf '%s %s %s\n' "${R_BPS[i]:-0}" "$((1000000 - ms))" "$i"
        done | sort -rn -k1,1 -k2,2 | awk '{ print $3 }'
    )
    SHOWN=${#RANKED[@]}
    for ((k = SPEED_TOP; k < ${#sorted[@]}; k++)); do
        i=${sorted[k]#* }
        [[ " ${top[*]} " == *" $i "* ]] || RANKED+=("$i")
    done
    return 0
}

show_results() {
    local k i name rate cur
    echo
    msg "Fastest mirrors:"
    fit name "mirror" "$NAME_W"
    printf '%s      %s %-*s %12s %10s%s\n' "$C_DIM" "$name" "$CC_W" "" "download" "latency" "$C_RESET"
    for ((k = 0; k < SHOWN; k++)); do
        i=${RANKED[k]}
        fit name "${M_HOST[i]}" "$NAME_W"
        if [ "${R_BPS[i]:-0}" -gt 0 ]; then fmt_size "${R_BPS[i]}"; rate="$FMT/s"; else rate="-"; fi
        cur=""; is_current "$i" && cur=" ${C_CYAN}[current]${C_RESET}"
        lat_color "${R_MS[i]}"
        country_cell "${M_CC[i]}"
        printf '   %s%d)%s %s%s%s %s %s%12s%s %s%7s ms%s%s\n' "$C_BLUE" $((k + 1)) "$C_RESET" \
            "$C_BOLD" "$name" "$C_RESET" "$CELL" \
            "$C_GREEN" "$rate" "$C_RESET" "$LAT_C" "${R_MS[i]}" "$C_RESET" "$cur"
    done
}

# ------------------------------------------------------------------ apt

# apt_update_step <n> <total> <mirror host>: runs apt-get update and returns
# 0 ok, 1 the mirror failed, 2 keyring problem, 3 other problem, 4 apt busy
apt_update_step() {
    local n=$1 total=$2 host=$3 log="$WORK/apt-update.log" pid rc tick=0
    LC_ALL=C apt-get update > "$log" 2>&1 < /dev/null &
    pid=$!
    hide_cursor
    while kill -0 "$pid" 2>/dev/null; do
        [ "$IS_TTY" = 1 ] && step_line "$n" "$total" "refreshing package lists" run "$tick"
        tick=$((tick + 1))
        sleep 0.15
    done
    wait "$pid"; rc=$?
    show_cursor
    APT_LOG=$log
    if grep -qiE "$KALI_KEY_ID|ED444FF07D8D0BF6" "$log" ||
        grep -E 'NO_PUBKEY|Missing key|EXPKEYSIG|KEYEXPIRED|is not signed' "$log" | grep -qF "$host"; then
        step_line "$n" "$total" "refreshing package lists" fail; return 2
    fi
    if grep -qE 'Could not get lock|Unable to lock|is held by process' "$log"; then
        step_line "$n" "$total" "refreshing package lists" fail; return 4
    fi
    if grep -E '^(Err:|E: Failed to fetch|W: Failed to fetch|E: The repository)' "$log" | grep -qF "$host"; then
        step_line "$n" "$total" "refreshing package lists" fail; return 1
    fi
    if [ "$rc" -ne 0 ]; then
        step_line "$n" "$total" "refreshing package lists" fail; return 3
    fi
    step_line "$n" "$total" "refreshing package lists" ok
    return 0
}

show_apt_errors() {
    grep -E '^(Err|E|W):' "$APT_LOG" | grep -F -- "$1" | head -n 6 | sed 's/^/    /'
}

# apply_mirror <new base URL>: backs up, rewrites and checks with apt
apply_mirror() {
    local new=${1%/} host old=$CUR_URI steps=3 res
    host=${new#*://}; host=${host%%/*}
    [ "$OPT_UPDATE" = 1 ] || steps=2
    if [ -n "$old" ] && [ "$(norm_uri "$old")" = "$(norm_uri "$new")" ] &&
        [ "${old%%://*}" = "${new%%://*}" ]; then
        msg "apt already uses $new"
        return 0
    fi
    echo
    info "from: $(mirror_label "$old" "$C_DIM")"
    info "to:   $(mirror_label "$new" "$C_GREEN")"
    if ! make_backup; then
        error "could not back up the apt sources to $BACKUP_ROOT"
        return 1
    fi
    step_line 1 "$steps" "backing up apt sources" ok
    if ! write_sources "$new"; then
        step_line 2 "$steps" "writing the new mirror" fail
        restore_dir "$BACKUP_DIR"
        error "could not write the apt sources, nothing was changed"
        return 1
    fi
    step_line 2 "$steps" "writing the new mirror" ok
    if [ "$OPT_UPDATE" != 1 ]; then
        msg "Done. Run 'apt-get update' to start using $host."
        return 0
    fi
    local repaired=0
    while :; do
        apt_update_step 3 "$steps" "$host"; res=$?
        case $res in
            0)
                msg "Done. apt now uses ${C_GREEN}$new${C_BOLD}"
                ;;
            1)
                error "apt could not use $host:"
                show_apt_errors "$host"
                restore_dir "$BACKUP_DIR"
                warn "rolled back to the previous mirror: $(mirror_label "$old")"
                return 1
                ;;
            2)
                if [ "$repaired" = 1 ]; then
                    error "apt still cannot verify the Kali repository:"
                    show_apt_errors ""
                    return 1
                fi
                error "apt cannot verify the Kali repository: the keyring lacks Kali's current signing key."
                info "Kali replaced its signing key in April 2025. Systems installed before then need the new keyring."
                if ask_yn "Install the new keyring from archive.kali.org?" Y && repair_keyring; then
                    repaired=1
                    continue
                fi
                info "The new mirror is set. Repair the keyring later with: m-switch.sh --keyring"
                return 1
                ;;
            3)
                warn "apt-get update reported problems that are not about the mirror:"
                show_apt_errors ""
                if grep -qE 'Problem parsing dependency|could not be parsed' "$APT_LOG"; then
                    info "apt $APT_VER is too old to read today's Kali package lists; any mirror gives this error."
                fi
                msg "apt now uses ${C_GREEN}$new${C_BOLD}"
                ;;
            4)
                error "apt is busy: another package manager holds its lock."
                info "The new mirror is set. Run 'apt-get update' once apt is free."
                return 1
                ;;
        esac
        return 0
    done
}

# check_entries: true when there is something to switch. Offers to add the
# default repository when apt has no Kali entry at all.
check_entries() {
    CREATE_DEFAULT=0
    local l
    for l in "${LEGACY[@]}"; do
        warn "retired release left as is: $l (only old.kali.org still hosts it)"
    done
    [ "${#E_URI[@]}" -gt 0 ] && return 0
    if [ "${#LEGACY[@]}" -gt 0 ]; then
        error "this Kali uses a retired release. Mirrors only carry kali-rolling and its branches."
        info "Upgrade to kali-rolling first: https://www.kali.org/docs/general-use/kali-branches/"
        return 1
    fi
    warn "apt has no Kali repository configured"
    ask_yn "Add the default kali-rolling repository?" Y || return 1
    CREATE_DEFAULT=1
}

# ------------------------------------------------------------------ keyring

# Keyring files apt reads for the Kali entries, in KR_FILES
kali_keyrings() {
    local i f seen=" "
    KR_FILES=()
    for i in "${!E_SB[@]}"; do
        f=${E_SB[i]}
        case $f in /*) ;; *) continue ;; esac
        case $seen in *" $f "*) continue ;; esac
        seen+="$f "; KR_FILES+=("$f")
    done
    [ "${#KR_FILES[@]}" -gt 0 ] && return 0
    [ -f /etc/apt/trusted.gpg ] && KR_FILES+=(/etc/apt/trusted.gpg)
    for f in /etc/apt/trusted.gpg.d/*.gpg /etc/apt/trusted.gpg.d/*.asc; do
        [ -e "$f" ] && KR_FILES+=("$f")
    done
    return 0
}

# keyring_has_key <file>: true when the file holds Kali's 2025 key. Works
# without gpg, on binary and armored keyrings.
keyring_has_key() {
    local f=$1 id
    [ -r "$f" ] || return 1
    id=$(printf '%s' "$KALI_KEY_ID" | tr 'A-F' 'a-f')
    if head -c 64 "$f" | grep -q -- '-----BEGIN PGP'; then
        sed -e '/^-----/d' -e '/^[A-Za-z-]*: /d' -e '/^=/d' "$f" | base64 -di 2>/dev/null
    else
        cat "$f"
    fi | od -An -v -tx1 | tr -d ' \n' | grep -q "$id"
}

# verify_signature <InRelease>: 0 valid, 1 invalid, 2 no way to tell
verify_signature() {
    local -a args=()
    local f rc
    if command -v sqv >/dev/null 2>&1 && sqv --help 2>&1 | grep -q -- --cleartext; then
        for f in "${KR_FILES[@]}"; do args+=(--keyring "$f"); done
        sqv "${args[@]}" --output /dev/null --cleartext "$1" >/dev/null 2>&1; rc=$?
        [ "$rc" -le 1 ] && return "$rc"
    fi
    if command -v gpgv >/dev/null 2>&1; then
        args=()
        for f in "${KR_FILES[@]}"; do
            case $f in *.asc) continue ;; esac
            args+=(--keyring "$f")
        done
        [ "${#args[@]}" -gt 0 ] || return 2
        mkdir -p "$WORK/gnupg" && chmod 700 "$WORK/gnupg"
        gpgv --homedir "$WORK/gnupg" "${args[@]}" "$1" >/dev/null 2>&1 && return 0
        return 1
    fi
    return 2
}

# fetch_inrelease <file>: a fresh InRelease from the mirror in use, or from
# kali.download, for signature checks
fetch_inrelease() {
    local base
    ensure_curl || return 1
    for base in "${CUR_URI%/}" "http://kali.download/kali"; do
        [ -n "$base" ] || continue
        if LC_ALL=C "$CURL" -s -L --max-redirs 3 --connect-timeout "$CONNECT_TIMEOUT" --max-time 30 \
            -o "$1" "$base/dists/$SUITE/InRelease" 2>/dev/null &&
            head -c 64 "$1" | grep -q 'BEGIN PGP SIGNED MESSAGE'; then
            FETCHED_FROM=${base#*://}; FETCHED_FROM=${FETCHED_FROM%%/*}
            return 0
        fi
    done
    return 1
}

# keyring_check [quiet]: 0 good, 1 missing the current key. Tries a real
# signature check first, then looks for the 2025 key in the files.
keyring_check() {
    local quiet=${1:-} ir="$WORK/InRelease.check" f rc
    kali_keyrings
    [ -n "$quiet" ] || msg "Checking the Kali archive keyring..."
    if [ "${#KR_FILES[@]}" -eq 0 ]; then
        [ -n "$quiet" ] || info "no keyring found for the Kali repository"
        return 1
    fi
    if [ -z "$quiet" ]; then
        if [ "${#KR_FILES[@]}" -le 2 ]; then info "keyring: ${KR_FILES[*]}"
        else info "keyring: ${#KR_FILES[@]} files in /etc/apt (trusted.gpg.d)"
        fi
        if fetch_inrelease "$ir"; then
            verify_signature "$ir"; rc=$?
            if [ "$rc" -eq 0 ]; then
                info "$SUITE signature from $FETCHED_FROM: ${C_GREEN}valid${C_RESET}"
                return 0
            elif [ "$rc" -eq 1 ]; then
                info "$SUITE signature from $FETCHED_FROM: ${C_RED}cannot be verified${C_RESET}"
                return 1
            fi
        fi
    fi
    for f in "${KR_FILES[@]}"; do
        if keyring_has_key "$f"; then
            [ -n "$quiet" ] || info "Kali signing key $KALI_KEY_ID (2025): ${C_GREEN}present${C_RESET}"
            return 0
        fi
    done
    [ -n "$quiet" ] || info "Kali signing key $KALI_KEY_ID (2025): ${C_RED}missing${C_RESET}"
    return 1
}

# Installs the keyring from archive.kali.org after checking it.
repair_keyring() {
    local tmp="$WORK/kali-archive-keyring.gpg" sum stamp i f ir="$WORK/InRelease.repair" signed=0
    require_root
    need_curl
    msg "Downloading the Kali archive keyring..."
    if ! LC_ALL=C "$CURL" -fsSL --connect-timeout "$CONNECT_TIMEOUT" --max-time 60 -o "$tmp" "$KEYRING_URL"; then
        error "could not download $KEYRING_URL"
        return 1
    fi
    sum=$(sha256sum "$tmp" | awk '{ print $1 }')
    if [ "$sum" = "$KEYRING_SHA256" ]; then
        info "checksum matches the keyring Kali published in April 2025"
    else
        # Kali may have published a newer keyring since this release of
        # M-Switch: accept it only if it verifies the live repository.
        KR_FILES=("$tmp")
        if fetch_inrelease "$ir" && verify_signature "$ir"; then
            info "newer keyring than M-Switch knows; it verifies the live $SUITE signature"
        else
            error "the downloaded keyring failed its checks, nothing was installed"
            return 1
        fi
    fi
    stamp=$(date +%Y%m%d-%H%M%S)
    mkdir -p "$BACKUP_ROOT" "${KEYRING_FILE%/*}"
    if [ -e "$KEYRING_FILE" ] && cp -L "$KEYRING_FILE" "$BACKUP_ROOT/keyring-$stamp.gpg" 2>/dev/null; then
        info "old keyring saved to $BACKUP_ROOT/keyring-$stamp.gpg"
    fi
    CRITICAL=1
    # cat keeps symlinks: newer Kali links the .gpg name to a .pgp file.
    cat "$tmp" > "$KEYRING_FILE" && chmod 644 "$KEYRING_FILE"
    for i in "${!E_SB[@]}"; do
        f=${E_SB[i]}
        [ -n "$f" ] && signed=1
        case $f in /*kali*) [ "$f" != "$KEYRING_FILE" ] && cat "$tmp" > "$f" ;; esac
    done
    # Entries without Signed-By read the keyrings in trusted.gpg.d.
    f=/etc/apt/trusted.gpg.d/kali-archive-keyring.gpg
    if [ "$signed" = 0 ] && [ ! -e "$f" ] && [ -d "${f%/*}" ]; then
        ln -s "$KEYRING_FILE" "$f"
    elif [ -f "$f" ] && [ ! -L "$f" ]; then
        cat "$tmp" > "$f"
    fi
    CRITICAL=0
    [ "$INTERRUPTED" = 1 ] && exit 130
    msg "Installed the new Kali archive keyring."
}

# ------------------------------------------------------------------ actions

action_list() {
    local i proto cur last=""
    msg "Built-in mirrors (${#M_PATH[@]}):"
    for i in "${!M_PATH[@]}"; do
        if [ "${M_CC[i]}" != "$last" ]; then last=${M_CC[i]}; country_header "$last"; fi
        proto="http, https"; [ "${M_PROTO[i]}" = h ] && proto="http only"
        cur=""; is_current "$i" && cur=" ${C_CYAN}[current]${C_RESET}"
        printf '  %s%3d)%s %-50s %s%s%s%s\n' "$C_BLUE" $((i + 1)) "$C_RESET" "${M_PATH[i]}" \
            "$C_DIM" "$proto" "$C_RESET" "$cur"
    done
}

action_status() {
    local i state n
    msg "System"
    info "${C_BOLD}$OS_NAME${OS_VER:+ $OS_VER}${C_RESET} ${C_DIM}($ARCH, apt ${APT_VER:-unknown}, bash ${BASH_VERSION%%(*})${C_RESET}"
    [ "$APT_HTTPS" = 1 ] || info "apt has no https support"
    msg "Kali repositories"
    if [ "${#E_URI[@]}" -eq 0 ]; then info "none found"; fi
    for i in "${!E_URI[@]}"; do
        state=""; [ "${E_STATE[i]}" = off ] && state=" ${C_DIM}(disabled)${C_RESET}"
        info "${E_FILE[i]}: ${E_TYPES[i]} ${E_URI[i]} ${E_SUITE[i]}$state"
    done
    for i in "${LEGACY[@]}"; do warn "retired release: $i"; done
    msg "Mirror in use"
    info "$(mirror_label "$CUR_URI" "$C_GREEN")"
    msg "Keyring"
    if keyring_check quiet; then info "Kali signing key $KALI_KEY_ID (2025): ${C_GREEN}present${C_RESET}"
    else info "Kali signing key $KALI_KEY_ID (2025): ${C_RED}missing${C_RESET} (repair with --keyring)"
    fi
    msg "Backups"
    list_backups
    n=${#B_PATH[@]}
    if [ "$n" -eq 0 ]; then info "none"; else info "$n, newest: ${B_LABEL[0]}"; fi
}

action_test() {
    need_curl
    rank || return 1
    show_results
}

action_auto() {
    local i
    require_root; need_curl
    check_entries || return 1
    rank || return 1
    show_results
    if is_current "${RANKED[0]}" && [ "${CUR_URI%%://*}" = "$PROTO" ]; then
        msg "You already use the fastest mirror (${M_HOST[${RANKED[0]}]})."
        return 0
    fi
    ask_number "$SHOWN" 1
    [ "$ANSWER" -eq 0 ] && { msg "Nothing changed."; return 0; }
    i=${RANKED[ANSWER - 1]}
    mirror_base "$i"
    apply_mirror "$BASE"
}

# Mirror list in columns, pacman's provider list style
# The mirrors grouped by country, like pacman groups providers by
# repository, numbered for picking.
show_mirror_list() {
    local i cols col=0 name mark last=""
    cols=$(((COLS - 4) / 34)); [ "$cols" -lt 1 ] && cols=1
    msg "There are ${#M_PATH[@]} mirrors:"
    for i in "${!M_PATH[@]}"; do
        if [ "${M_CC[i]}" != "$last" ]; then
            [ "$col" -gt 0 ] && printf '\n'
            col=0; last=${M_CC[i]}
            country_header "$last"
        fi
        [ "$col" -eq 0 ] && printf '  '
        name=${M_HOST[i]}
        [ "${M_PROTO[i]}" = h ] && name="$name (http)"
        fit name "$name" 28
        mark=" "; is_current "$i" && mark="${C_CYAN}*${C_RESET}"
        printf '%s%3d)%s%s%s' "$C_BLUE" $((i + 1)) "$C_RESET" "$mark" "$name"
        col=$((col + 1))
        if [ "$col" -ge "$cols" ]; then printf '\n'; col=0; fi
    done
    [ "$col" -gt 0 ] && printf '\n'
    is_current_any && printf '  %s*%s %s= mirror in use%s\n' "$C_CYAN" "$C_RESET" "$C_DIM" "$C_RESET"
}

is_current_any() {
    local i
    for i in "${!M_PATH[@]}"; do is_current "$i" && return 0; done
    return 1
}

action_pick() {
    local i
    require_root
    check_entries || return 1
    if [ -n "$ACTION_ARG" ]; then
        if find_mirror "$ACTION_ARG"; then :
        elif [[ $ACTION_ARG == http://* || $ACTION_ARG == https://* ]]; then
            [ -z "$OPT_PROTO" ] && PROTO=${ACTION_ARG%%://*}
            add_custom_mirror "$ACTION_ARG"
        else
            error "unknown mirror: $ACTION_ARG (see --list, or give a full URL)"
            return 1
        fi
        i=$FOUND
    else
        show_mirror_list
        echo
        ask_number "${#M_PATH[@]}" 1
        [ "$ANSWER" -eq 0 ] && { msg "Nothing changed."; return 0; }
        i=$((ANSWER - 1))
    fi
    if [ "$PROTO" = https ] && [ "${M_PROTO[i]}" = h ]; then
        warn "${M_HOST[i]} has no https, using http for it"
    fi
    if ensure_curl; then
        R_STATE=(); R_MS=(); R_EPOCH=(); R_WHY=()
        msg "Checking ${M_HOST[i]}..."
        probe_all "$i"
        if [ "${R_STATE[i]}" != ok ]; then
            ask_yn "${M_HOST[i]} did not answer correctly. Use it anyway?" N || return 1
        fi
    fi
    mirror_base "$i"
    apply_mirror "$BASE"
}

action_official() {
    local new="$PROTO://$OFFICIAL_MIRROR"
    require_root
    check_entries || return 1
    info "http.kali.org sends each download to a mirror near you."
    ask_yn "Switch to $new?" Y || return 0
    apply_mirror "$new"
}

action_backup() {
    require_root
    if [ "${#SRC_FILES[@]}" -eq 0 ]; then
        error "there are no apt source files to back up"
        return 1
    fi
    make_backup || { error "could not write to $BACKUP_ROOT"; return 1; }
    msg "Saved ${#SRC_FILES[@]} apt source files to $BACKUP_DIR"
}

action_restore() {
    local k pick
    require_root
    list_backups
    if [ "${#B_PATH[@]}" -eq 0 ]; then
        error "no backups found in $BACKUP_ROOT"
        return 1
    fi
    msg "There are ${#B_PATH[@]} backups:"
    for k in "${!B_PATH[@]}"; do printf '   %d) %s\n' $((k + 1)) "${B_LABEL[k]}"; done
    echo
    ask_number "${#B_PATH[@]}" 1
    [ "$ANSWER" -eq 0 ] && { msg "Nothing changed."; return 0; }
    pick=${B_PATH[ANSWER - 1]}
    # Keep the current state too, so the restore can be undone.
    make_backup && info "current sources saved to $BACKUP_DIR"
    if [ "$pick" = legacy ]; then
        CRITICAL=1; cat "$LEGACY_BACKUP" > /etc/apt/sources.list; CRITICAL=0
        [ -f /etc/apt/sources.list.d/kali.sources ] &&
            warn "kali.sources also exists now; apt may list Kali twice"
    else
        restore_dir "$pick"
    fi
    refresh
    msg "Restored. Mirror in use: $(mirror_label "$CUR_URI")"
    if [ "$OPT_UPDATE" = 1 ] && ask_yn "Run apt-get update now?" Y; then
        local host=${CUR_URI#*://}
        apt_update_step 1 1 "${host%%/*}" || show_apt_errors ""
    fi
}

action_keyring() {
    if keyring_check; then
        msg "The Kali archive keyring is up to date."
        return 0
    fi
    echo
    info "Kali replaced its signing key in April 2025. Systems installed before then need the new keyring."
    ask_yn "Install the new keyring from archive.kali.org?" Y || return 1
    repair_keyring || return 1
    keyring_check || return 1
    if [ "$OPT_UPDATE" = 1 ] && ask_yn "Run apt-get update now?" Y; then
        local host=${CUR_URI#*://}
        apt_update_step 1 1 "${host%%/*}" || { show_apt_errors ""; return 1; }
    fi
}

menu_item() {
    printf '   %s%s)%s %s\n' "$C_BLUE" "$1" "$C_RESET" "$2"
}

menu() {
    local choice other
    require_root
    banner
    while :; do
        refresh
        other=https; [ "$PROTO" = https ] && other=http
        echo
        msg "System"
        info "${C_BOLD}$OS_NAME${OS_VER:+ $OS_VER}${C_RESET} ${C_DIM}($ARCH, apt ${APT_VER:-unknown})${C_RESET}"
        info "mirror: $(mirror_label "$CUR_URI" "$C_GREEN")"
        echo
        msg "What do you want to do?"
        menu_item 1 "Rank mirrors and switch to the fastest ${C_GREEN}(recommended)${C_RESET}"
        menu_item 2 "Pick a mirror from the list"
        menu_item 3 "Rank mirrors only ${C_DIM}(change nothing)${C_RESET}"
        menu_item 4 "Switch back to the official redirector ${C_DIM}(http.kali.org)${C_RESET}"
        menu_item 5 "Back up apt sources"
        menu_item 6 "Restore a backup"
        menu_item 7 "Check the Kali archive keyring"
        menu_item 8 "Use $other instead of $PROTO"
        menu_item 0 "Quit"
        echo
        printf '%s::%s%s Enter a selection (default=1):%s ' "$C_BLUE" "$C_RESET" "$C_BOLD" "$C_RESET"
        read -r choice || { echo; return 0; }
        echo
        case ${choice:-1} in
            1) action_auto ;;
            2) ACTION_ARG=""; action_pick ;;
            3) action_test ;;
            4) action_official ;;
            5) action_backup ;;
            6) action_restore ;;
            7) action_keyring ;;
            8)
                if [ "$other" = https ] && [ "$APT_HTTPS" = 0 ]; then
                    error "apt here cannot use https (install apt-transport-https)"
                else
                    OPT_PROTO=$other; msg "Using $other from now on."
                fi
                ;;
            0|q|Q) return 0 ;;
            *) error "invalid selection: $choice" ;;
        esac
    done
}

# ------------------------------------------------------------------ main

set_action() {
    if [ -n "$ACTION" ] && [ "$ACTION" != "$1" ]; then
        echo "error: choose one operation at a time (see --help)" >&2
        exit 1
    fi
    ACTION=$1
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case $1 in
            -a|--auto) set_action auto ;;
            -t|--test) set_action test ;;
            -m|--mirror)
                set_action pick
                [ -n "${2:-}" ] || { echo "error: $1 needs a mirror" >&2; exit 1; }
                ACTION_ARG=$2; shift
                ;;
            --mirror=*) set_action pick; ACTION_ARG=${1#*=} ;;
            -o|--official) set_action official ;;
            -b|--backup) set_action backup ;;
            -r|--restore) set_action restore ;;
            -k|--keyring) set_action keyring ;;
            -s|--status) set_action status ;;
            -l|--list) set_action list ;;
            --http) OPT_PROTO=http ;;
            --https) OPT_PROTO=https ;;
            -j|--jobs)
                case ${2:-} in
                    ''|*[!0-9]*) echo "error: $1 needs a number" >&2; exit 1 ;;
                esac
                JOBS=$((10#$2)); shift
                if [ "$JOBS" -lt 1 ] || [ "$JOBS" -gt 64 ]; then
                    echo "error: --jobs must be between 1 and 64" >&2; exit 1
                fi
                ;;
            -y|--yes|--noconfirm) OPT_YES=1 ;;
            --no-update) OPT_UPDATE=0 ;;
            --no-color|--nocolor) OPT_COLOR=never ;;
            --no-candy) OPT_CANDY=0 ;;
            -h|--help) ACTION=help ;;
            -V|--version) ACTION=version ;;
            *) echo "error: unknown option: $1 (see --help)" >&2; exit 1 ;;
        esac
        shift
    done
}

main() {
    parse_args "$@"
    setup_output
    case $ACTION in
        help) usage; exit 0 ;;
        version) banner; exit 0 ;;
    esac
    load_mirrors
    if command -v stdbuf >/dev/null 2>&1; then LINEBUF=(stdbuf -oL); fi
    WORK=$(mktemp -d "${TMPDIR:-/tmp}/m-switch.XXXXXX") || die "could not create a temporary folder"
    trap on_exit EXIT
    trap on_interrupt INT TERM
    detect_system
    refresh
    [ "$ACTION" = list ] && { action_list; exit 0; }
    require_kali
    case $ACTION in
        "") menu ;;
        auto) action_auto ;;
        test) action_test ;;
        pick) action_pick ;;
        official) action_official ;;
        backup) action_backup ;;
        restore) action_restore ;;
        keyring) action_keyring ;;
        status) action_status ;;
    esac
}

main "$@"
