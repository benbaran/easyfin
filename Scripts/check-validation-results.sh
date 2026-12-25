#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 10 ]]; then
    echo "Usage: $0 DOCS_ONLY CHANGES_RESULT DOCS_RESULT CORE_RESULT IOS_LONG_RESULT IOS_REST_RESULT TVOS_RESULT RELEASE_RESULT SMOKE_RESULT EVENT_NAME" >&2
    exit 1
fi

echo "Docs only: $1; changes: $2; docs: $3; core: $4; iOS long: $5; iOS rest: $6; tvOS: $7; release: $8; smoke: $9; event: ${10}"
# Only pull requests run the smoke test; other events run the full suites with Xcode 27.
expected_smoke=skipped
[[ "$1" == false && "${10}" == pull_request ]] && expected_smoke=success
if [[ "$2" == success && "$9" == "$expected_smoke" ]]; then
    if [[ "$1" == true && "$3" == success && "$4" == skipped &&
        "$5" == skipped && "$6" == skipped && "$7" == skipped && "$8" == skipped ]]; then
        exit 0
    fi
    if [[ "$1" == false && "$3" == skipped && "$4" == success &&
        "$5" == success && "$6" == success && "$7" == success && "$8" == success ]]; then
        exit 0
    fi
fi
echo "The required validation jobs did not all succeed." >&2
exit 1
