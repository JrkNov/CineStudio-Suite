#!/usr/bin/env bash
set -e
VER="${1:-0.2.1}"
export DEBFULLNAME="JrkNov" DEBEMAIL="jrknov@github.com" VISUAL=true EDITOR=true
mkdir -p dist
sed -i "s/version: '[^']*'/version: '$VER'/" meson.build
dch -v "${VER}-1" -D unstable "Release v${VER}" </dev/null || true
debian/rules clean
fakeroot debian/rules binary
echo "SUCCESS: dist/cinestudio-suite_${VER}-1_*.deb built."
