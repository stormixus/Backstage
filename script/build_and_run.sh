#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/Backstage.app"
if [[ -n "${BACKSTAGE_STAGE:-}" ]]; then
  mkdir -p "$BACKSTAGE_STAGE"
  app="$(cd "$BACKSTAGE_STAGE" && pwd)/Backstage.app"
  [[ ! -e "$app" && ! -L "$app" ]] || { echo "Use a new staging directory" >&2; exit 1; }
fi
bin="$app/Contents/MacOS/Backstage"
mode=${1:-run}
case "$mode" in --build|--debug|--verify|--logs|--telemetry|run) ;; *) exit 2 ;; esac
./script/sparkle.sh
swift build -c release
if [[ -f "$bin" ]]; then
  while read -r pid; do
    if [[ "$(ps -p "$pid" -o comm= || true)" == "$bin" ]]; then
      kill -TERM "$pid"
    fi
  done < <(pgrep -x Backstage || true)
fi
mkdir -p "$app/Contents/Frameworks"
# SwiftPM derives the local package identity from the checkout directory.
identity=$(basename "$PWD" | tr '[:upper:]' '[:lower:]')
sparkle=".build/artifacts/$identity/Sparkle"
[[ -d "$sparkle/Sparkle.xcframework" ]] || { echo "Sparkle artifact missing: $sparkle" >&2; exit 1; }
ditto "$sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
codesign --verify --strict --deep "$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/"{MacOS,Resources} .build/Icon.iconset
install -m 755 "$(swift build -c release --show-bin-path)/Backstage" "$bin"
cp "$sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
swift script/Icon.swift .build/Icon.iconset
iconutil -c icns .build/Icon.iconset -o "$app/Contents/Resources/Icon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Backstage</string>
<key>CFBundleExecutable</key><string>Backstage</string>
<key>CFBundleIdentifier</key><string>local.backstage.portal</string>
<key>CFBundleIconFile</key><string>Icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.6.2</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>CFBundleLocalizations</key><array><string>ko</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
python3 script/release.py "$app/Contents/Info.plist" --configure
worker="$app/Contents/XPCServices/local.backstage.portal.inspector.xpc"
mkdir -p "$worker/Contents/MacOS"
install -m 755 "$(swift build -c release --show-bin-path)/BackstageWorker" "$worker/Contents/MacOS/BackstageWorker"
cat > "$worker/Contents/Info.plist" <<'XPC'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.backstage.portal.inspector</string>
<key>CFBundleExecutable</key><string>BackstageWorker</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>XPCService</key><dict><key>ServiceType</key><string>Application</string></dict>
</dict></plist>
XPC
sign=(--force --sign -)
if [[ -n "${BACKSTAGE_SIGN_IDENTITY:-}" ]]; then
  sign=(--force --timestamp --options runtime --sign "$BACKSTAGE_SIGN_IDENTITY")
  framework="$app/Contents/Frameworks/Sparkle.framework"
  nested="$framework/Versions/B"
  for component in "$nested"/XPCServices/{Installer,Downloader}.xpc "$nested/Autoupdate" "$nested/Updater.app" "$framework"; do
    codesign "${sign[@]}" "$component"
  done
fi
codesign "${sign[@]}" "$worker"
codesign "${sign[@]}" "$app"
codesign --verify --strict --deep "$app"
case "$mode" in
  --build) exit 0 ;;
  --debug) exec lldb "$bin" ;;
  --verify)
    check=$(mktemp "/tmp/BackstageCheck.XXXXXX")
    trap 'rm -f "$check"' EXIT
    /usr/bin/open -g -n --stdout "$check" "$app" --args --check-ipc
    for ((i=0;i<80;i++)); do grep -q IPC_OK "$check" && break; sleep .1; done
    grep -E 'SPARKLE_(IDLE|CONFIGURED)' "$check"
    grep LOGIN_STATUS "$check"
    grep IPC_OK "$check" ;;
  run|--logs|--telemetry) /usr/bin/open -n "$app" ;;
  *) exit 2 ;;
esac
case "$mode" in
  --verify) sleep 2; pgrep -x Backstage | while read -r pid; do ps -p "$pid" -o comm= || true; done | grep -Fx "$bin" ;;
  --logs) /usr/bin/log stream --info --predicate 'process == "Backstage"' ;;
  --telemetry) /usr/bin/log stream --info --predicate 'subsystem == "local.backstage.portal"' ;;
esac
