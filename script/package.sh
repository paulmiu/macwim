#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
case "${1:-}" in
  local) mode=local ;;
  release)
    mode=release
    : "${MACWIM_DEVELOPER_ID:?Set the Developer ID Application certificate fingerprint}"
    : "${MACWIM_NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
    security find-identity -v -p codesigning | awk -v id="$MACWIM_DEVELOPER_ID" '
      $2 == toupper(id) && /"Developer ID Application: / { found=1 }
      END { exit !found }' || { echo "No matching Developer ID Application identity" >&2; exit 1; }
    ;;
  *) echo "Usage: $0 local|release" >&2; exit 2 ;;
esac

./script/test.sh
mkdir -p build
work=$(mktemp -d "$PWD/build/package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
xcodebuild -quiet -project macWim.xcodeproj -scheme macWim -configuration Release \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$work/derived" \
  CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build
app="$work/derived/Build/Products/Release/macWim.app"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == io.github.paulmiu.macwim ]]
archs=$(lipo -archs "$app/Contents/MacOS/macWim")
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]
cmp LICENSE "$app/Contents/Resources/LICENSE"
cmp Vendor/ISS/InstantSpaceSwitcher-LICENSE.txt "$app/Contents/Resources/InstantSpaceSwitcher-LICENSE.txt"
xcrun strip -S -x "$app/Contents/MacOS/macWim"
if grep -aErq '/Users/|/private/var/folders/|/Volumes/' "$app"; then
  echo "Local paths found in app bundle" >&2
  exit 1
fi
if [[ "$mode" == local ]]; then
  codesign --force --sign - --options runtime "$app"
  name="macWim-$version-local"
else
  codesign --force --timestamp --options runtime --sign "$MACWIM_DEVELOPER_ID" "$app"
  name="macWim-$version"
fi
codesign --verify --deep --strict "$app"
if [[ "$mode" == release ]]; then
  ditto -c -k --norsrc --keepParent "$app" "$work/submission.zip"
  xcrun notarytool submit "$work/submission.zip" --keychain-profile "$MACWIM_NOTARY_PROFILE" \
    --wait --output-format json > "$work/result.json"
  if [[ "$(plutil -extract status raw "$work/result.json")" != Accepted ]]; then
    echo "Notarization failed. Check notarytool history and log." >&2
    exit 1
  fi
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose "$app"
fi
ditto -c -k --norsrc --keepParent "$app" "$work/$name.zip"
ditto -x -k "$work/$name.zip" "$work/unpacked"
codesign --verify --deep --strict "$work/unpacked/macWim.app"
if [[ "$mode" == release ]]; then
  xcrun stapler validate "$work/unpacked/macWim.app"
fi
(cd "$work"; shasum -a 256 "$name.zip" > "$name.zip.sha256")
mkdir -p "build/$mode"
mv "$work/$name.zip" "$work/$name.zip.sha256" "build/$mode/"
echo "Created build/$mode/$name.zip and checksum"
