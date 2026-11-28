#!/bin/zsh
# Çentik'i derler, /Applications'a kurar ve başlatır.
set -e
cd "$(dirname "$0")"
./build.sh
pkill -x Centik 2>/dev/null && sleep 1 || true
rm -rf "/Applications/Çentik.app"
cp -R "build/Çentik.app" /Applications/
open "/Applications/Çentik.app"
echo "Kuruldu: /Applications/Çentik.app"
