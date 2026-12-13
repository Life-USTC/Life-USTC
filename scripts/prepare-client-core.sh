#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
package_dir="$repo_dir/Packages/LifeClientCore"
fixture_dir="$package_dir/Tests/LifeClientCoreTests/Fixtures"

if [[ $# -gt 1 || (${1:-} != "" && ${1:-} != "--fixtures-only") ]]; then
    printf 'Usage: %s [--fixtures-only]\n' "$0" >&2
    exit 2
fi

export GOCACHE="${GOCACHE:-$package_dir/.build/go-cache}"
export GOMODCACHE="${GOMODCACHE:-$package_dir/.build/go-mod-cache}"
mkdir -p "$GOCACHE" "$GOMODCACHE" "$fixture_dir"
cd "$package_dir/Mobile"

go mod download github.com/Life-USTC/client-core
core_dir="$(go list -m -f '{{.Dir}}' github.com/Life-USTC/client-core)"

install -m 644 "$core_dir/calendar/testdata/calendar_cases.json" "$fixture_dir/calendar_cases.json"
install -m 644 "$core_dir/calendar/testdata/teaching_week_cases.json" "$fixture_dir/teaching_week_cases.json"
install -m 644 "$core_dir/young/testdata/query_cases.json" "$fixture_dir/young_query_cases.json"
install -m 644 "$core_dir/pagination/testdata/progress_cases.json" "$fixture_dir/page_progress_cases.json"
install -m 644 "$core_dir/ustc/testdata/course_table_cases.json" "$fixture_dir/ustc_course_table_cases.json"
install -m 644 "$core_dir/ustc/testdata/academic_cases.json" "$fixture_dir/ustc_academic_cases.json"
install -m 644 "$core_dir/ustc/testdata/blackboard_cases.json" "$fixture_dir/ustc_blackboard_cases.json"
install -m 644 "$core_dir/ustc/testdata/static_cases.json" "$fixture_dir/ustc_static_cases.json"
install -m 644 "$core_dir/ustc/testdata/cas_native_cases.json" "$fixture_dir/ustc_cas_native_cases.json"

if [[ ${1:-} == "--fixtures-only" ]]; then
    exit 0
fi

export GOBIN="$package_dir/.build/bin"
export PATH="$GOBIN:$PATH"
mkdir -p "$GOBIN" "$package_dir/Frameworks"
go install golang.org/x/mobile/cmd/gomobile golang.org/x/mobile/cmd/gobind

gomobile bind -target=ios,iossimulator,macos -iosversion=17.0 -macosversion=13.0 -prefix LifeCore \
    -o "$package_dir/Frameworks/LifeCore.xcframework" .
