#!/bin/bash
# Build the release zips: dist/DeltaruneMultiplayer-linux.zip and -windows.zip
#   tools/package.sh [UTMT root]     (default ~/tools/UndertaleModTool; needs the .NET 10 SDK)
# Linux: self-contained single-file drm-patcher. Windows: self-contained drm-patcher.exe + runtime DLLs.
# Both get mod/, GameSpecificData/, the installer scripts, README.md, LICENSE and THIRD_PARTY.md.
# Used by .github/workflows/build.yml; works the same locally.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
UTMT=$(cd "${1:-$HOME/tools/UndertaleModTool}" && pwd)
OUT=$ROOT/build/package
rm -rf "$OUT" && mkdir -p "$OUT" "$ROOT/dist"
pub() { # rid singlefile dir
	dotnet publish "$ROOT/patcher/DRMPatcher.csproj" -c Release -r "$1" --self-contained \
		-p:PublishSingleFile="$2" -p:IncludeNativeLibrariesForSelfExtract="$2" -p:DebugType=none \
		-p:GenerateDocumentationFile=false -p:UTMTRoot="$UTMT" -o "$3" -nologo
	find "$3" \( -name '*.pdb' -o -name '*.xml' -o -name '*.nupkg' \) -delete
}
for os in linux windows; do
	D=$OUT/DeltaruneMultiplayer-$os
	if [ $os = linux ]; then pub linux-x64 true "$D"; cp "$ROOT"/installer/*.sh "$D/"; chmod +x "$D"/*.sh "$D/drm-patcher"
	else pub win-x64 false "$D"; cp "$ROOT"/installer/*.bat "$D/"; fi
	(cd "$ROOT" && git ls-files -z mod | xargs -0 -I{} install -D -m644 {} "$D/{}")
	cp "$ROOT/README.md" "$ROOT/LICENSE" "$ROOT/THIRD_PARTY.md" "$D/"
	rm -f "$ROOT/dist/DeltaruneMultiplayer-$os.zip"
	(cd "$OUT" && zip -qrDX "$ROOT/dist/DeltaruneMultiplayer-$os.zip" "DeltaruneMultiplayer-$os")
done
ls -la "$ROOT/dist"
