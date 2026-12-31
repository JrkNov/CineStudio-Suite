#!/usr/bin/env bash
set -e
VER="${1:-0.1.0}"
sed -i "s/version: '[^']*'/version: '$VER'/" meson.build
dch -v "${VER}-1" -D unstable "Release v${VER}" 2>/dev/null || true
dpkg-buildpackage -us -uc -b
mkdir -p dist
mv ../cinestudio-suite_${VER}-1_*.deb dist/
echo "SUCCESS: dist/cinestudio-suite_${VER}-1_*.deb built."
