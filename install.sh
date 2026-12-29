#!/bin/sh
# Builds blood-typo and puts it in ~/.local/bin, or in the folder given as the first argument.
set -eu
cd "$(dirname "$0")"
dir=${1:-$HOME/.local/bin}
command -v blood >/dev/null || { echo "install.sh: needs Blood 0.0.26, see https://blood-lang.org" >&2; exit 1; }
blood pkg fetch >/dev/null
blood build typo.main --release -o ./blood-typo
mkdir -p "$dir"
# A new file, so a running copy isn't changed under itself.
cp ./blood-typo "$dir/blood-typo.new"
mv "$dir/blood-typo.new" "$dir/blood-typo"
echo "installed $dir/blood-typo"
case ":$PATH:" in *":$dir:"*) ;; *) echo "note: $dir is not on your PATH" ;; esac
