#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 0 ]]; then
    printf 'Usage: %s\n' "$0" >&2
    exit 2
fi
if [[ "$(uname -s)" != "Darwin" ]]; then
    printf 'The application checks require macOS 13 or later.\n' >&2
    exit 1
fi

swift build
marketbar_bin_dir="$(swift build --show-bin-path)"
"$marketbar_bin_dir/TickerCoreTests"
"$marketbar_bin_dir/MarketBar" --self-test
swiftc -parse-as-library Sources/MarketBar/PreferenceMigration.swift scripts/check-preferences.swift -o "$marketbar_bin_dir/PreferenceChecks"
"$marketbar_bin_dir/PreferenceChecks"
printf 'All offline checks passed.\n'
