#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
plist_path="$project_dir/Packaging/Info.plist"
default_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist_path")"
version="${1:-$default_version}"

build_dir="$project_dir/.build"
app_dir="$build_dir/FocusLedger.app"
dist_dir="$project_dir/dist"
dmg_staging="$build_dir/dmg-staging"

zip_name="FocusLedger-${version}-macOS-universal.zip"
dmg_name="FocusLedger-${version}-macOS-universal.dmg"

cd "$project_dir"

echo "==> Building arm64 release binary..."
swift build -c release --arch arm64
arm64_bin="$(swift build -c release --arch arm64 --show-bin-path)/FocusLedger"

echo "==> Building x86_64 release binary..."
swift build -c release --arch x86_64
x86_64_bin="$(swift build -c release --arch x86_64 --show-bin-path)/FocusLedger"

echo "==> Assembling universal FocusLedger.app..."
rm -rf "$app_dir"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"

lipo -create "$arm64_bin" "$x86_64_bin" -output "$app_dir/Contents/MacOS/FocusLedger"
chmod +x "$app_dir/Contents/MacOS/FocusLedger"

cp "$plist_path" "$app_dir/Contents/Info.plist"
cp "$project_dir/Packaging/FocusLedger.icns" "$app_dir/Contents/Resources/FocusLedger.icns"
cp "$project_dir/Packaging/ThirdPartyNotices.txt" "$app_dir/Contents/Resources/ThirdPartyNotices.txt"

codesign --force --deep --sign - "$app_dir"
codesign --verify --deep --strict "$app_dir"
lipo -info "$app_dir/Contents/MacOS/FocusLedger"

echo "==> Packaging release artifacts into $dist_dir..."
rm -rf "$dist_dir" "$dmg_staging"
mkdir -p "$dist_dir" "$dmg_staging"

ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$dist_dir/$zip_name"

cp -R "$app_dir" "$dmg_staging/FocusLedger.app"
ln -s /Applications "$dmg_staging/Applications"
hdiutil create \
  -volname "FocusLedger $version" \
  -srcfolder "$dmg_staging" \
  -ov \
  -format UDZO \
  "$dist_dir/$dmg_name" >/dev/null
rm -rf "$dmg_staging"

(
  cd "$dist_dir"
  shasum -a 256 "$dmg_name" "$zip_name" > SHA256SUMS.txt
)

ls -lh "$dist_dir"
cat "$dist_dir/SHA256SUMS.txt"
