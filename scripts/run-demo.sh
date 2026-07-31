#!/bin/zsh

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$PROJECT_ROOT/scripts/build-app.sh"

if [ "$#" -gt 0 ]; then
    open "$PROJECT_ROOT/dist/GitDeck.app" --args "$@"
else
    open "$PROJECT_ROOT/dist/GitDeck.app"
fi
