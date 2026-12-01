#!/usr/bin/env bash
set -euo pipefail

if (( $# > 1 )); then
  printf 'Usage: bash Tests/Performance/run-collection-benchmark.sh [BASELINE_REF]\n' >&2
  exit 1
fi
repo="$(cd "$(dirname "$0")/../.." && pwd)"
temp_dir="$(mktemp -d /private/tmp/usagebar-collection-benchmark.XXXXXX)"
trap 'rm -rf "$temp_dir"' EXIT
sources=Sources/CodexUsageMenuBar

compile() {
  local source_dir="$1" output="$2"
  xcrun swiftc -O -swift-version 6 -parse-as-library \
    "$source_dir/CatCatalog.swift" "$source_dir/CatCollectionStore.swift" "$source_dir/CatDatabase.swift" \
    "$source_dir/CatUsageProviders.swift" "$source_dir/UsageAnalytics.swift" "$source_dir"/Providers/*.swift \
    "$repo/Tests/Performance/CatCollectionBenchmark.swift" -lsqlite3 -o "$output"
}

if (( $# == 1 )); then
  reference="$(git -C "$repo" rev-parse --verify --end-of-options "$1^{commit}")"
  mkdir -p "$temp_dir/baseline"
  git -C "$repo" archive "$reference" "$sources" | tar -xf - -C "$temp_dir/baseline"
  compile "$temp_dir/baseline/$sources" "$temp_dir/baseline-run"
fi
mkdir -p "$temp_dir/current/$sources"
rsync -a "$repo/$sources/" "$temp_dir/current/$sources/"
compile "$temp_dir/current/$sources" "$temp_dir/current-run"

if (( $# == 1 )); then
  printf '\nBaseline %.7s\n' "$reference"
  "$temp_dir/baseline-run"
fi
printf '\nCurrent worktree\n'
"$temp_dir/current-run"
