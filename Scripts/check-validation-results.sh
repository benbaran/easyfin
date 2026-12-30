#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 13 ]]; then
    echo "Usage: $0 DOCS_ONLY CHANGES_RESULT DOCS_RESULT CORE_RESULT IOS_1_RESULT IOS_2_RESULT IOS_REST_RESULT TVOS_RESULT RELEASE_RESULT SMOKE_RESULT IPAD_RESULT MAC_RESULT EVENT_NAME" >&2
    exit 1
fi

echo "Docs only: $1; changes: $2; docs: $3; core: $4; iOS 1: $5; iOS 2: $6; iOS rest: $7; tvOS: $8; release: $9; smoke: ${10}; iPad: ${11}; Mac: ${12}; event: ${13}"
case "$1" in
    true) expected="success success skipped skipped skipped skipped skipped skipped skipped skipped skipped" ;;
    false)
        # Pull requests run the smoke test. Other events run the full suites with Xcode 27 and the iPad tests.
        if [[ "${13}" == pull_request ]]; then
            expected="success skipped success success success success success success success skipped success"
        else
            expected="success skipped success success success success success success skipped success success"
        fi
        ;;
    *) expected="" ;;
esac
if [[ "${*:2:11}" != "$expected" ]]; then
    echo "The required validation jobs did not all succeed." >&2
    exit 1
fi
