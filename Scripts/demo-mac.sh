#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
bash ./Scripts/test-mac.sh build-for-testing
open -n "${CINEWISP_LOCAL_DERIVED_DATA:-$PWD/.build/ui-validation}/mac/Build/Products/Debug/Cinewisp.app" \
    --args -ApplePersistenceIgnoreState YES -demo-mode
