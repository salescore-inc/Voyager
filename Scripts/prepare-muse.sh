#!/bin/bash
# Install only the pinned native runtime and notices. No Python interpreter is required.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
version=0.1.0rc7
build="${MUSE_BUILD_DIR:-$root/.build}"
target="$build/muse-$version"
if [[ "$(uname -m)" != arm64 || "$(sw_vers -productVersion | cut -d . -f1)" -lt 26 ]]; then
    echo 'Muse requires Apple Silicon and macOS 26 or later.' >&2
    exit 1
fi
mkdir -p "$build"
scratch="$(mktemp -d "$build/muse-install.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    "https://files.pythonhosted.org/packages/55/7b/f59b7ad2859e022845149d600e2ab2131e65e8292e9ef20e37c68a86b27a/muse_inference-$version-py3-none-macosx_26_0_arm64.whl" -o native.whl
echo 'bf16a1e9bb79dfa890cd3e6a3732c7974f99ad60f4bd2ee44e4c57a871271ec5  native.whl' | shasum -a 256 -c - >&2
unzip -qj native.whl "*/muse_inference/_native/*" "*/licenses/*" -d native
codesign --verify native/muse_glimmer_batching_worker
if [[ -e "$target" ]]; then
    diff -qr native "$target" >&2
else
    mv native "$target"
fi
printf '%s\n' "$target"
