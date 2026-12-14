#!/bin/bash

set -xeuo pipefail

cd "$(dirname "$0")/.."
scripts/prepare-client-core.sh
xcodegen

project=(-project Life-USTC.xcodeproj -scheme Life-USTC)
if command -v xcode-build-server >/dev/null; then
    xcode-build-server config "${project[@]}"
fi

build=(xcodebuild "${project[@]}" -configuration Debug -quiet build)
if command -v xcbeautify >/dev/null; then
    "${build[@]}" | xcbeautify
else
    exec "${build[@]}"
fi
