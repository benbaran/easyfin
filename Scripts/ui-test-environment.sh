#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 GITHUB_EVENT_NAME" >&2
    exit 1
fi

case "$1" in
    pull_request | push)
        runner=macos-15
        xcode=16.4
        runtime=18-5
        ;;
    schedule | workflow_dispatch)
        runner=xcode-27
        xcode=27.2
        runtime=27-2
        ;;
    *)
        echo "Unsupported workflow event: $1" >&2
        exit 1
        ;;
esac

echo "runner=$runner"
echo "developer_dir=/Applications/Xcode_$xcode.app/Contents/Developer"
echo "ios_runtime=com.apple.CoreSimulator.SimRuntime.iOS-$runtime"
echo "tvos_runtime=com.apple.CoreSimulator.SimRuntime.tvOS-$runtime"
