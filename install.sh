#!/usr/bin/env bash
#
# Installs (or upgrades / removes) the Node.js + npm build that this repo's
# GitHub Actions workflow publishes. Ubuntu / Debian family, x86_64 only.
#
#   curl -fsSL https://github.com/OWNER/REPO/releases/latest/download/install.sh | bash
#
# Options (append after:  | bash -s -- ):
#   --version 26.1.0   install a specific release instead of the newest one
#   --prefix DIR       install somewhere else, e.g. "$HOME/.local" (no sudo needed)
#   --force            reinstall even if that version is already present
#   --uninstall        remove what this script installed
#
set -euo pipefail

REPO="${NODE_BUILD_REPO:-__REPO__}"
PREFIX="/usr/local"
WANT_VERSION=""
ACTION="install"
FORCE=0
BUILD_GLIBC="2.39"   # glibc of the Ubuntu 24.04 runner the binaries are built on

say()  { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: install.sh [--version X.Y.Z] [--prefix DIR] [--force] [--uninstall]

  --version X.Y.Z   install a specific release instead of the newest one
  --prefix DIR      install into DIR (default /usr/local; sudo is used if needed)
  --force           reinstall even if that version is already installed
  --uninstall       remove the files this script installed

Environment:
  NODE_BUILD_REPO=owner/repo   which repo's releases to install from
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --version)   [ $# -ge 2 ] || die "--version needs a value"; WANT_VERSION="$2"; shift 2 ;;
    --prefix)    [ $# -ge 2 ] || die "--prefix needs a value";  PREFIX="$2";       shift 2 ;;
    --force)     FORCE=1; shift ;;
    --uninstall) ACTION="uninstall"; shift ;;
    -h|--help)   usage; exit 0 ;;
    *)           die "unknown option: $1 (try --help)" ;;
  esac
done

case "$REPO" in
  */*) ;;
  *) die "this copy of install.sh doesn't know its repo; run with NODE_BUILD_REPO=owner/repo" ;;
esac
case "$PREFIX" in
  /*) ;;
  *) die "--prefix must be an absolute path" ;;
esac

[ "$(uname -m)" = "x86_64" ] || die "this build is for x86_64 (amd64); this machine is $(uname -m)"
for c in curl tar xz sha256sum; do
  command -v "$c" >/dev/null 2>&1 || die "missing '$c' - install it with: sudo apt install curl xz-utils"
done

# Use sudo only if we can't write to the prefix ourselves.
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if ! mkdir -p "$PREFIX" 2>/dev/null || [ ! -w "$PREFIX" ]; then
    command -v sudo >/dev/null 2>&1 || die "need root to write to $PREFIX and sudo was not found"
    SUDO="sudo"
  fi
fi

STATE_DIR="$PREFIX/share/node-from-source"
MANIFEST="$STATE_DIR/manifest.txt"

remove_installed() {
  [ -f "$MANIFEST" ] || return 0
  say "Removing previously installed files"
  awk -v p="$PREFIX" '{ print p "/" $0 }' "$MANIFEST" | $SUDO xargs -d '\n' rm -f --
  # Remove directories that are now empty (never the top-level bin/lib/include/share).
  sed 's|/[^/]*$||' "$MANIFEST" | sort -u \
    | awk -F/ -v p="$PREFIX" 'NF >= 2 { print NF "\t" p "/" $0 }' \
    | sort -rn | cut -f2- \
    | $SUDO xargs -d '\n' -r rmdir 2>/dev/null || true
  $SUDO rm -f -- "$MANIFEST"
  $SUDO rmdir -- "$STATE_DIR" 2>/dev/null || true
}

if [ "$ACTION" = "uninstall" ]; then
  [ -f "$MANIFEST" ] || die "nothing to uninstall: no install record at $MANIFEST"
  remove_installed
  say "Node.js removed from $PREFIX"
  exit 0
fi

# ---- work out which release to install ------------------------------------
if [ -n "$WANT_VERSION" ]; then
  TAG="node-v${WANT_VERSION#v}"
else
  final_url=$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest") \
    || die "could not reach https://github.com/$REPO (is the repo public?)"
  TAG="${final_url##*/}"
  case "$TAG" in
    node-v[0-9]*) ;;
    *) die "no Node.js release found in $REPO yet - run its 'Build Node.js' workflow first" ;;
  esac
fi
VERSION="${TAG#node-}"

if [ "$FORCE" -eq 0 ] && [ -x "$PREFIX/bin/node" ] \
   && [ "$("$PREFIX/bin/node" --version 2>/dev/null || true)" = "$VERSION" ]; then
  say "Node.js $VERSION is already installed in $PREFIX (use --force to reinstall)"
  exit 0
fi

# ---- download and verify ---------------------------------------------------
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ASSET="node-$VERSION-linux-x64.tar.xz"
BASE="https://github.com/$REPO/releases/download/$TAG"

say "Downloading Node.js $VERSION"
curl -fSL --progress-bar -o "$WORK/$ASSET" "$BASE/$ASSET" \
  || die "download failed: $BASE/$ASSET"
curl -fsSL -o "$WORK/SHA256SUMS" "$BASE/SHA256SUMS" \
  || die "could not download the checksum file"

say "Verifying checksum"
( cd "$WORK" && grep " $ASSET\$" SHA256SUMS | sha256sum -c --quiet - ) \
  || die "checksum verification failed - not installing"

glibc=$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{ print $2 }' || true)
if [ -n "$glibc" ] && [ "$(printf '%s\n%s\n' "$glibc" "$BUILD_GLIBC" | sort -V | head -n1)" != "$BUILD_GLIBC" ]; then
  warn "this system has glibc $glibc, older than $BUILD_GLIBC used for the build; node may fail to start"
fi

# ---- install ---------------------------------------------------------------
remove_installed

say "Installing into $PREFIX"
$SUDO mkdir -p "$PREFIX" "$STATE_DIR"
$SUDO tar -xJf "$WORK/$ASSET" -C "$PREFIX" --strip-components=1 --no-same-owner

# Record every installed file so upgrades and --uninstall are clean.
tar -tJf "$WORK/$ASSET" | sed 's|^[^/]*/||' | grep -v -e '^$' -e '/$' \
  | $SUDO tee "$MANIFEST" >/dev/null

say "Installed:"
printf '    node %s\n    npm  %s\n' "$("$PREFIX/bin/node" --version)" "$("$PREFIX/bin/npm" --version)"

case ":$PATH:" in
  *":$PREFIX/bin:"*) ;;
  *) warn "$PREFIX/bin is not on your PATH. Add this to ~/.profile:  export PATH=\"$PREFIX/bin:\$PATH\"" ;;
esac
found=$(command -v node 2>/dev/null || true)
if [ -n "$found" ] && [ "$found" != "$PREFIX/bin/node" ]; then
  warn "your shell currently finds node at $found first (try: hash -r, or open a new terminal)"
fi
