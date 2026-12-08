#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
config=${CONFIG:-release}
flags=(-c "$config" --disable-sandbox --cache-path "$PWD/.build/spm-cache")
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
swift build "${flags[@]}"
bin=$(swift build "${flags[@]}" --show-bin-path)
app="Trips.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp "$bin/Trips" "$app/MacOS/Trips"
cp Resources/Info.plist "$app/"
cp Resources/AppIcon.icns Tools/expenses "$app/Resources/"
codesign --force --sign - Trips.app
codesign --verify --strict Trips.app
echo "Built $PWD/Trips.app"
