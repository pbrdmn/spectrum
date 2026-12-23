#!/usr/bin/env bash
# Build every export target with the current commit baked into the
# dev-build label (Spectrum vX.Y.Z (dev build <hash>[-dirty])).
set -euo pipefail
cd "$(dirname "$0")/.."

HASH=$(git rev-parse --short HEAD)
DIRTY=false
if [ -n "$(git status --porcelain -- . ':!scripts/build_info.gd')" ]; then
	DIRTY=true
fi

cat > scripts/build_info.gd <<EOF
## Build metadata, rewritten by tools/export.sh before every export.
## Do not edit by hand: the committed values describe the last build.
const COMMIT := "$HASH"
const DIRTY := $DIRTY
EOF

GODOT=${GODOT:-godot}
"$GODOT" --headless --export-release "Web" export/web/index.html
"$GODOT" --headless --export-release "Linux" export/linux/spectrum.x86_64
"$GODOT" --headless --export-release "LinuxServer" \
	export/linux-server/spectrum_server.x86_64
if [ "${SKIP_WINDOWS:-0}" != "1" ] \
	&& find "${HOME}/.local/share/godot/export_templates" \
		-name "windows_release_x86_64.exe" 2>/dev/null | grep -q .; then
	mkdir -p export/windows
	"$GODOT" --headless --export-release "Windows" export/windows/spectrum.exe
else
	echo "skipping Windows export (Windows export template not installed)"
fi
echo "built $HASH (dirty=$DIRTY)"
