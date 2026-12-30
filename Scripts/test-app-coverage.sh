#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-app-coverage.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
unset GITHUB_STEP_SUMMARY

mkdir "$work_dir/bin"
printf '#!/usr/bin/env bash\ncat "$MOCK_REPORT"\n' >"$work_dir/bin/xcrun"
chmod +x "$work_dir/bin/xcrun"
export MOCK_REPORT="$work_dir/report.json"

file() {
    mkdir -p "$(dirname "$work_dir/code/$1")"
    echo "import ${4:-Foundation}" >"$work_dir/code/$1"
    printf '{"path": "%s", "coveredLines": %s, "executableLines": %s}' "$work_dir/code/$1" "$2" "$3"
}
report() {
    PATH="$work_dir/bin:$PATH" bash "$repo_root/Scripts/report-app-coverage.sh" result
}

cat >"$MOCK_REPORT" <<EOF
{"targets": [
    {"name": "Cinewisp.app", "files": [
        $(file Shared/Library/HomeModel.swift 90 100), $(file Shared/Playback/NowPlaying.swift 10 100),
        $(file Shared/Library/PersonView.swift 0 500 SwiftUI), $(file Shared/Design/PageStates.swift 0 500 SwiftUI),
        $(file Shared/Demo/SampleServer.swift 0 500), $(file Sources/CinewispCore/Item.swift 0 500)
    ]},
    {"name": "Other.framework", "files": [$(file Shared/Other.swift 0 500)]}
]}
EOF
expected="App model line coverage: 50.0%

Least tested:

- NowPlaying.swift: 10.0% of 100 lines
- HomeModel.swift: 90.0% of 100 lines"
if [[ "$(report)" != "$expected" ]]; then
    echo "Unexpected app coverage:" >&2
    report >&2
    exit 1
fi
echo '{"targets": []}' >"$MOCK_REPORT"
if report >/dev/null 2>&1; then
    echo "Expected missing app coverage to be rejected." >&2
    exit 1
fi
echo "App coverage checks passed."
