#!/bin/bash
set -euo pipefail
if [[ $# != 2 || ! -f "$2" ]]; then
  echo "Usage: bash tvOS/prepare.sh appletvos|appletvsimulator path/to/game.gba" >&2
  exit 2
fi
case "$2" in *.gb|*.gbc|*.gba) ;; *) exit 2;; esac
game="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
cd "$(dirname "$0")/.."
bash tvOS/core.sh "$1"
mkdir -p .local/TVGame
staged=$(mktemp .local/tv-game.XXXXXX)
trap 'rm -f "$staged"' EXIT
cp "$game" "$staged"
rm -f .local/TVGame/Test.{gb,gbc,gba}
mv "$staged" ".local/TVGame/Test.${game##*.}"
cp tvOS/project.yml .local/tv.yml
xcodegen generate --spec .local/tv.yml
