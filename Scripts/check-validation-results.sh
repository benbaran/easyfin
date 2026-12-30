#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 11 ]]; then
    echo "Usage: $0 DOCS_ONLY CHANGES_RESULT DOCS_RESULT CORE_RESULT IOS_RESULT TVOS_RESULT RELEASE_RESULT SMOKE_RESULT IPAD_RESULT MAC_RESULT EVENT_NAME" >&2
    exit 1
fi

echo "Docs only: $1; changes: $2; docs: $3; core: $4; iOS: $5; tvOS: $6; release: $7; smoke: $8; iPad: $9; Mac: ${10}; event: ${11}"
case "$1" in
    true) expected="success success skipped skipped skipped skipped skipped skipped skipped" ;;
    false)
        # Pull requests run the smoke test. Other events run the full suites with Xcode 27 and the iPad tests.
        if [[ "${11}" == pull_request ]]; then
            expected="success skipped success success success success success skipped success"
        else
            expected="success skipped success success success success skipped success success"
        fi
        ;;
    *) expected="" ;;
esac
if [[ "${*:2:9}" != "$expected" ]]; then
    echo "The required validation jobs did not all succeed." >&2
    exit 1
fi
