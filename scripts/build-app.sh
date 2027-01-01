#!/usr/bin/env bash
# VERSION=0.1.7 sets the version. UNIVERSAL=1 builds for Intel and Apple Silicon in one app.
set -euo pipefail

VERSION="${VERSION:-0.1.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MIN_MACOS="$(sed -n 's/^MIN_MACOS=//p' scripts/install.sh)"
[[ -n "$MIN_MACOS" ]] || { echo "MIN_MACOS is missing in scripts/install.sh" >&2; exit 1; }

APP="$ROOT/dist/AgentTerminal.app"
BINARIES=()
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  # One build command for both chips needs full Xcode, so run one per chip, side by side in their own folders.
  BUILDS=()
  for arch in x86_64 arm64; do
    swift build -c release --triple "$arch-apple-macosx$MIN_MACOS.0" --scratch-path "$ROOT/.build/release-$arch" &
    BUILDS+=($!)
    BINARIES+=("$ROOT/.build/release-$arch/$arch-apple-macosx/release/AgentTerminal")
  done
  for build in "${BUILDS[@]}"; do wait "$build"; done
else
  swift build -c release
  BINARIES+=("$ROOT/.build/release/AgentTerminal")
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/AgentTerminal"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# Updates use the same installer as the first install.
cp "$ROOT/scripts/install.sh" "$ROOT/scripts/agent-terminal" "$APP/Contents/Resources/"
# macOS plays only sounds that are inside the app.
cp /System/Library/Sounds/{Glass,Funk}.aiff "$APP/Contents/Resources/"

cat >"$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>AgentTerminal</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>dev.agentterminal.app</string>
	<key>CFBundleName</key>
	<string>Agent Terminal</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>$VERSION</string>
	<key>CFBundleVersion</key>
	<string>${VERSION##*.}</string>
	<key>LSMinimumSystemVersion</key>
	<string>$MIN_MACOS.0</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoadsInWebContent</key>
		<true/>
	</dict>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
	<key>CFBundleDisplayName</key>
	<string>Agent Terminal</string>
</dict>
</plist>
PLIST

chmod +x "$APP/Contents/MacOS/AgentTerminal"
codesign --sign - --force --deep "$APP"

echo "Built $APP"