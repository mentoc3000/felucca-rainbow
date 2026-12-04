#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail

installer="$(cd "$(dirname "$0")/.." && pwd)/tools/install-dev-fm1.sh"
if [[ ! -f "$installer" ]]; then
    echo "Missing dev installer: $installer" >&2
    exit 1
fi

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
git init -q -b dev "$fixture/remote"
git -C "$fixture/remote" config user.name "Installer Test"
git -C "$fixture/remote" config user.email "installer-test@example.com"
printf '%s\n' original > "$fixture/remote/version"
git -C "$fixture/remote" add version
git -C "$fixture/remote" commit -qm original
git clone -q "$fixture/remote" "$fixture/checkout"
git -C "$fixture/checkout" checkout -qb main

# Use a real Git fetch and snapshot. Replace the compiler and physical device
# with fixtures so the test needs neither a toolchain nor an FM-1.
mkdir -p "$fixture/remote/tools" "$fixture/checkout/tools" "$fixture/bin"
cat > "$fixture/bin/uv" <<'EOF'
#!/bin/bash
set -eu
while [[ "$1" != -- ]]; do shift; done
shift
exec "$@"
EOF
cat > "$fixture/remote/tools/build.py" <<'EOF'
import sys
from pathlib import Path

assert sys.argv[1:] == ["--board", "fm1"]
version = Path("version").read_text()
assert version.strip() == "latest"
assert not Path("fail-build").exists()
Path("build").mkdir()
Path("build/felucca.fwsc").write_text(version)
EOF
cat > "$fixture/remote/tools/fm1_install.py" <<'EOF'
import sys
from pathlib import Path

assert sys.argv[1:] == ["--port", "Melodee FM-1", "build/felucca.fwsc"]
assert Path(sys.argv[-1]).read_text().strip() == "latest"
print("Installed latest with confirmation enabled")
EOF
printf '%s\n' latest > "$fixture/remote/version"
chmod +x "$fixture/bin/uv"
git -C "$fixture/remote" add .
git -C "$fixture/remote" commit -qm latest
cp "$installer" "$fixture/checkout/tools/install-dev-fm1.sh"
printf '%s\n' 'local change' > "$fixture/checkout/version"
export PATH="$fixture/bin:$PATH"
ln -s "$(command -v python3)" "$fixture/bin/python"
unset FM1_PORT

output=$(bash "$fixture/checkout/tools/install-dev-fm1.sh")
[[ "$output" == *"$(git -C "$fixture/remote" rev-parse HEAD)"* ]]
[[ "$output" == *"Installed latest with confirmation enabled"* ]]
[[ "$(git -C "$fixture/checkout" branch --show-current)" == main ]]
[[ "$(cat "$fixture/checkout/version")" == "local change" ]]

output=$(bash "$fixture/checkout/tools/install-dev-fm1.sh" --build-only)
[[ "$output" != *"Installed latest"* ]]
package=${output##*$'\n'}
[[ "$(cat "$package")" == latest ]]

touch "$fixture/remote/fail-build"
git -C "$fixture/remote" add fail-build
git -C "$fixture/remote" commit -qm broken
if output=$(bash "$fixture/checkout/tools/install-dev-fm1.sh" 2>&1); then
    echo "The installer accepted a failed firmware build" >&2
    exit 1
fi
[[ "$output" != *"Installed latest"* ]]
echo "Dev installer tests passed"
