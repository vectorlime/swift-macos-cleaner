#!/bin/bash
# Builds the application and puts it into /Applications.
set -euo pipefail
cd "$(dirname "$0")"

if pgrep -xq MacCleaner; then
  echo "Quit Mac Cleaner first." >&2
  exit 1
fi
# Spotlight would show a build left here as a second copy of the application.
trap 'rm -rf build' EXIT
xcodebuild -project MacCleaner.xcodeproj -scheme MacCleaner -configuration Release \
  -derivedDataPath build -destination "generic/platform=macOS" -quiet build
rm -rf /Applications/MacCleaner.app
ditto build/Build/Products/Release/MacCleaner.app /Applications/MacCleaner.app
echo "Installed: /Applications/MacCleaner.app"
