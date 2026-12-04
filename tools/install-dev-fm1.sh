#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: tools/install-dev-fm1.sh [--build-only]

Fetch origin/dev, build it for the FM-1 and prompt before installing over USB MIDI.
Use --build-only to get the package path without opening a MIDI connection.
Set FM1_PORT to override the default MIDI port name, Melodee FM-1.

Requires uv, the JieLi toolchain and the AC79 SDK (see BUILDING.md).
On macOS, install Homebrew's fribidi for Pillow and start Docker.
EOF
}

case "$#:${1:-}" in
    0:|1:--build-only) ;;
    1:-h|1:--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

if ! command -v uv >/dev/null; then
    echo "Install uv to run the build and MIDI tools with Python 3.12." >&2
    exit 1
fi

repo=$(cd "$(dirname "$0")/.." && pwd)
git -C "$repo" fetch --no-tags --no-write-fetch-head origin \
    +refs/heads/dev:refs/remotes/origin/dev
revision=$(git -C "$repo" rev-parse --verify 'refs/remotes/origin/dev^{commit}')
printf 'Building origin/dev at %s\n' "$revision"

# Build from a fresh snapshot so checkout edits and old packages cannot get in.
mkdir -p "$repo/build"
snapshot=$(mktemp -d "$repo/build/fm1-dev.XXXXXXXX")
trap 'rm -rf -- "$snapshot"' EXIT
git -C "$repo" archive "$revision" | tar -xf - -C "$snapshot"

cd "$snapshot"
python_env=(uv run --no-project --python 3.12
    --with Pillow --with fonttools --with mido --with python-rtmidi --)

# On macOS, Pillow loads FriBiDi at runtime from the library search path.
if [[ "$(uname -s)" == Darwin ]] && command -v brew >/dev/null; then
    fribidi_lib="$(brew --prefix fribidi)/lib"
    export DYLD_FALLBACK_LIBRARY_PATH="$fribidi_lib${DYLD_FALLBACK_LIBRARY_PATH:+:$DYLD_FALLBACK_LIBRARY_PATH}"
fi

JIELI_TOOLCHAIN="${JIELI_TOOLCHAIN:-$HOME/.jieli/toolchain}" \
AC79_SDK="${AC79_SDK:-$HOME/fw-AC79_AIoT_SDK}" \
    "${python_env[@]}" python tools/build.py --board fm1
package=build/felucca.fwsc
if [[ ! -s "$package" ]]; then
    echo "The build did not produce $package." >&2
    exit 1
fi

if [[ "${1:-}" == --build-only ]]; then
    trap - EXIT
    printf '%s\n' "$snapshot/$package"
else
    "${python_env[@]}" python tools/fm1_install.py \
        --port "${FM1_PORT:-Melodee FM-1}" "$package"
fi
