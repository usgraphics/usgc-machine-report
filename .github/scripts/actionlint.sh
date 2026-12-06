#!/usr/bin/env bash
set -euo pipefail

if ! command -v shellcheck >/dev/null 2>&1; then
    echo 'ShellCheck must be on PATH for actionlint. Install shellcheck-py==0.11.0.1.' >&2
    exit 1
fi

exec actionlint "$@"
