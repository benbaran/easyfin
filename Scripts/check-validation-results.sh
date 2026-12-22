#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 8 ]]; then
    echo "Usage: $0 DOCS_ONLY CHANGES_RESULT DOCS_RESULT CORE_RESULT IOS_LONG_RESULT IOS_REST_RESULT TVOS_RESULT RELEASE_RESULT" >&2
    exit 1
fi

echo "Docs only: $1; changes: $2; docs: $3; core: $4; iOS long: $5; iOS rest: $6; tvOS: $7; release: $8"
if [[ "$2" == success ]]; then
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
