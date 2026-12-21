#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 4 ]]; then
    echo "Usage: $0 CORE_RESULT IOS_LONG_RESULT IOS_REST_RESULT TVOS_RESULT" >&2
    exit 1
fi

echo "Core: $1; iOS long: $2; iOS rest: $3; tvOS: $4"
if [[ "$1" != success || "$2" != success || "$3" != success || "$4" != success ]]; then
    echo "All validation jobs must succeed." >&2
    exit 1
fi
