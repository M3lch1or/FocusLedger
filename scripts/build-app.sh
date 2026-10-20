#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
configuration="${1:-release}"
build_dir="$project_dir/.build"
app_dir="$build_dir/FocusLedger.app"

cd "$project_dir"
swift build -c "$configuration"

binary_path="$(swift build -c "$configuration" --show-bin-path)/FocusLedger"
rm -rf "$app_dir"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"
cp "$binary_path" "$app_dir/Contents/MacOS/FocusLedger"
cp "$project_dir/Packaging/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/Packaging/FocusLedger.icns" "$app_dir/Contents/Resources/FocusLedger.icns"
cp "$project_dir/Packaging/ThirdPartyNotices.txt" "$app_dir/Contents/Resources/ThirdPartyNotices.txt"
codesign --force --deep --sign - "$app_dir"

echo "$app_dir"
