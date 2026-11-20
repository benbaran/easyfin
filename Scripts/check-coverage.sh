#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
minimum_coverage=85

profile="$(find "$repo_root/.build" -type f -name default.profdata -print | head -1)"
test_binary="$(
    find "$repo_root/.build" \
        -type f \
        -path "*.xctest/Contents/MacOS/*" \
        -perm -111 \
        -print | head -1
)"

if [[ -z "$profile" || -z "$test_binary" ]]; then
    echo "Coverage data was not found. Run swift test with coverage enabled." >&2
    exit 1
fi

report="$(
    xcrun llvm-cov report \
        "$test_binary" \
        -instr-profile="$profile" \
        -ignore-filename-regex='Tests/|EasyFinCoreTests-p|KeychainCredentialDataStore|JellyfinUDPDiscoveryTransport|LocalNetworkCandidateProvider'
)"
coverage="$(
    printf '%s\n' "$report" |
        awk '$1 == "TOTAL" { sub(/%$/, "", $10); print $10; exit }'
)"

if [[ -z "$coverage" ]]; then
    echo "Could not determine line coverage." >&2
    exit 1
fi

echo "EasyFinCore line coverage: ${coverage}% (required: ${minimum_coverage}%)"
awk -v coverage="$coverage" -v minimum="$minimum_coverage" '
    BEGIN {
        if (coverage + 0 < minimum + 0) {
            exit 1
        }
    }
' || {
    echo "Coverage gate failed." >&2
    exit 1
}
