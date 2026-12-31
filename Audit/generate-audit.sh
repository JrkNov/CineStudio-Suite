#!/usr/bin/env bash
set -e
mkdir -p Audit
OUT="Audit/audit_$(date +%Y%m%d_%H%M%S).txt"
head -n 2000 meson.build debian/control data/style.css src/*.vala > "$OUT"
echo "Audit saved to: $OUT"
