#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

swift build --product ExampleHelper
swift build --product FilmCraft
bin="$(swift build --show-bin-path)"
app="$PWD/.build/demo/FilmCraft.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Helpers" "$contents/Resources"

cp Examples/FilmCraft/Info.plist "$contents/"
ditto Examples/FilmCraft/Skills "$contents/Resources/Skills"
ditto "$bin/MCPKit_MCPKit.bundle" "$contents/Resources/MCPKit_MCPKit.bundle"
install -m 755 "$bin/FilmCraft" "$contents/MacOS/FilmCraft"
install -m 755 "$bin/ExampleHelper" "$contents/Helpers/filmcraft-cli"

codesign --force --sign - "$contents/Helpers/filmcraft-cli"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
