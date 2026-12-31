#!/usr/bin/env bash
set -e
VER="${1:-0.1.0}"
export DEBFULLNAME="JrkNov" DEBEMAIL="jrknov@github.com" VISUAL=true EDITOR=true
sed -i "s/version: '[^']*'/version: '$VER'/" meson.build
dch -v "${VER}-1" -D unstable "Release v${VER}" </dev/null || true
dpkg-buildpackage -us -uc -b
mkdir -p dist
mv ../cinestudio-suite_${VER}-1_*.deb dist/
echo "SUCCESS: dist/cinestudio-suite_${VER}-1_*.deb built."
