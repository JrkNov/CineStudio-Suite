#!/usr/bin/env bash
set -e
OUT="Audit/audit_$(date +%Y%m%d_%H%M%S).txt"
{
  echo "=== CINESTUDIO-SUITE AUDIT ($(date -Iseconds)) ==="
  git status -s
  echo "--- FILES ---"
  find src data debian meson.build build-suite.sh -maxdepth 3 | sort
  echo "--- CODE ---"
  head -n 500 meson.build src/*.vala
} > "$OUT"
echo "Audit saved to $OUT"
