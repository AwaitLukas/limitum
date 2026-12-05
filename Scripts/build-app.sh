#!/bin/sh
set -eu

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
output_dir="$project_dir/dist"
app_dir="$output_dir/Limitum.app"

cd "$project_dir"
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"

mkdir -p "$output_dir"
staging="$(mktemp -d "$output_dir/.limitum-build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
bundle="$staging/Limitum.app"

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$binary_dir/Limitum" "$bundle/Contents/MacOS/Limitum"
cp "$project_dir/Assets/Info.plist" "$bundle/Contents/Info.plist"

xcrun actool "$project_dir/Assets/Limitum.icon" \
    --compile "$bundle/Contents/Resources" \
    --platform macosx --target-device mac --minimum-deployment-target 15.0 \
    --app-icon Limitum --bundle-identifier com.awaitlukas.limitum \
    --enable-on-demand-resources NO --output-format human-readable-text \
    --output-partial-info-plist "$staging/Icon.plist" </dev/null

(
    cd "$staging"
    /usr/libexec/PlistBuddy -c "Merge Icon.plist" Limitum.app/Contents/Info.plist
)
codesign --force --sign - "$bundle"

if [ -e "$app_dir" ]; then
    mv "$app_dir" "$staging/previous.app"
fi
if ! mv "$bundle" "$app_dir"; then
    if [ -e "$staging/previous.app" ]; then mv "$staging/previous.app" "$app_dir"; fi
    exit 1
fi
printf '\nBuilt %s\n' "$app_dir"
