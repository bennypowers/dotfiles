#!/usr/bin/env bash
set -euo pipefail

rc="$HOME/.eixrc"
line="source $HOME/.eixrc"

touch "$rc"
grep -qxF "$line" "$rc" || printf '%s\n' "$line" >>"$rc"
