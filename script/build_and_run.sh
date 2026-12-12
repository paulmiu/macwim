#!/usr/bin/env bash
set -euo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mode="${1:-run}"
case "$mode" in run|--build|--debug|--logs|--telemetry|--verify) ;; *) exit 2 ;; esac

xcodebuild -quiet -project macWim.xcodeproj -scheme macWim -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
app="$PWD/build/DerivedData/Build/Products/Debug/macWim.app"
if [ "$mode" = --build ]; then exit 0; fi

codesign --force --sign "${MACWIM_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
pkill -x macWim >/dev/null 2>&1 || true

if [ "$mode" = --debug ]; then exec lldb -- "$app/Contents/MacOS/macWim"; fi
/usr/bin/open "$app"
case "$mode" in
    --logs|--telemetry) exec /usr/bin/log stream --style compact --info --predicate 'subsystem == "io.github.paulmiu.macwim"' ;;
    --verify)
        for _ in {1..20}; do
            if pgrep -x macWim >/dev/null; then exit 0; fi
            sleep 0.25
        done
        exit 1 ;;
esac
