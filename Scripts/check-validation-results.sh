#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 CORE_RESULT IOS_RESULT TVOS_RESULT" >&2
    exit 1
fi

echo "Core: $1; iOS: $2; tvOS: $3"
if [[ "$1" != success || "$2" != success || "$3" != success ]]; then
    echo "All validation jobs must succeed." >&2
    exit 1
fi
