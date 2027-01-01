#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-nightly.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

cat >"$work_dir/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$1 $2" == "issue list" ]]; then
    # GitHub finds nothing for other ways to write the author, and every failure would open another issue.
    [[ " $* " == *' --author github-actions[bot] '* ]] || { echo '[]'; exit 0; }
    cat "$NIGHTLY_ISSUES"
else
    echo "$1 $2 $3" >>"$NIGHTLY_LOG"
fi
STUB
chmod +x "$work_dir/gh"

check() {
    local issues="$1" result="$2" expected="$3"
    printf '%s' "$issues" >"$work_dir/issues"
    : >"$work_dir/log"
    PATH="$work_dir:$PATH" NIGHTLY_ISSUES="$work_dir/issues" NIGHTLY_LOG="$work_dir/log" \
        bash "$repo_root/Scripts/report-nightly.sh" "$result" "https://example.test/run" >/dev/null
    if [[ "$(cat "$work_dir/log")" != "$expected" ]]; then
        echo "Unexpected nightly report for $result with $issues: $(cat "$work_dir/log")" >&2
        exit 1
    fi
}

open='[{"number":7,"title":"Nightly validation is failing"}]'
other='[{"number":3,"title":"Something else"}]'
check "$other" failure "issue create --title"
check "$open" failure "issue comment 7"
check "$open" success "issue close 7"
check "$other" success ""
check "$open" cancelled ""
echo "Nightly report checks passed."
