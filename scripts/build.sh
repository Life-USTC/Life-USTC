#!/bin/bash

set -xeuo pipefail

cd "$(dirname "$0")/.."
scripts/prepare-core-sdk.sh
xcodegen
xcode-build-server config -project Life-USTC.xcodeproj -scheme Life-USTC
exec xcodebuild -project "Life-USTC.xcodeproj" -scheme "Life-USTC" -configuration Debug -quiet build | xcbeautify
