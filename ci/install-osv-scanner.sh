#!/bin/sh
# install-osv-scanner.sh — install the pinned osv-scanner into a CI job container.
#
# Version AND sha256 pins come from versions.env (OSV_SCANNER_VERSION,
# OSV_SCANNER_SHA256_LINUX_<ARCH>). The release binary is downloaded straight from
# GitHub, checked against the pin for this machine's architecture, and only then
# installed into $BIN (default /usr/local/bin).
#
# Runs in the audit jobs' node image (alpine), on x86_64 (shared runners) and aarch64
# (the macOS runner's Linux containers). Needs curl or wget, sha256sum.
#
# Usage: sh ci/install-osv-scanner.sh   (template .osv_scanner, .gitlab/ci/02_test.yml)
set -eu

_versions="$(cd "$(dirname "$0")/.." && pwd)/versions.env"
_get() { sed -n "s/^$1=//p" "${_versions}"; }

case "$(uname -m)" in
  x86_64 | amd64) _arch=X86_64 _asset_arch=amd64 ;;
  aarch64 | arm64) _arch=AARCH64 _asset_arch=arm64 ;;
  *) echo "install-osv-scanner: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

_v=$(_get OSV_SCANNER_VERSION)
_sha=$(_get "OSV_SCANNER_SHA256_LINUX_${_arch}")
[ -n "${_v}" ] || { echo "install-osv-scanner: versions.env lacks OSV_SCANNER_VERSION" >&2; exit 1; }
# A malformed pin must fail here: GNU `sha256sum -c` only WARNS about an improperly
# formatted line, skips it and still exits 0 — the binary would install unverified.
printf '%s' "${_sha}" | grep -Eqx '[0-9a-f]{64}' ||
  { echo "install-osv-scanner: ${_arch} sha256 pin '${_sha}' in versions.env is not 64 hex digits" >&2; exit 1; }

BIN="${BIN:-/usr/local/bin}"
mkdir -p "${BIN}"
_tmp=$(mktemp -d)
trap 'rm -rf "${_tmp}"' EXIT

_url="https://github.com/google/osv-scanner/releases/download/v${_v}/osv-scanner_linux_${_asset_arch}"
# 3 attempts either way (busybox wget has no --tries)
if command -v curl >/dev/null 2>&1; then
  curl -fsSL --retry 3 -o "${_tmp}/osv-scanner" "${_url}"
else
  wget -q -O "${_tmp}/osv-scanner" "${_url}" ||
    { sleep 2; wget -q -O "${_tmp}/osv-scanner" "${_url}"; } ||
    { sleep 5; wget -q -O "${_tmp}/osv-scanner" "${_url}"; }
fi
printf '%s  %s\n' "${_sha}" "${_tmp}/osv-scanner" | sha256sum -c - >/dev/null || {
  echo "install-osv-scanner: sha256 mismatch against versions.env — refusing to install" >&2
  exit 1
}
chmod +x "${_tmp}/osv-scanner"
mv "${_tmp}/osv-scanner" "${BIN}/osv-scanner"

echo "install-osv-scanner: osv-scanner ${_v} (${_arch}) in ${BIN}"
