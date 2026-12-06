#!/usr/bin/env bash
set -euo pipefail

rc="$HOME/.eixrc"
out="${XDG_CONFIG_HOME:-$HOME/.config}/eix/noctalia.eixrc"

if [ -f "$rc" ]; then
    tmp="$(mktemp "$rc.tmp.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    grep -v 'eix/noctalia\.eixrc' "$rc" >"$tmp" || true
    cat "$tmp" >"$rc"
fi
rm -f -- "$out"
