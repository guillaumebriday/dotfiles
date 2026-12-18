#!/usr/bin/env bash
set -euo pipefail

user_dir="$HOME/Library/Application Support/VSCodium/User"

# Symlinked, so a change made in the editor's settings lands straight in the repo
mkdir -p "$user_dir"
ln -fs ~/dotfiles/vscodium/{settings,keybindings}.json "$user_dir/"

# codium comes with the apps step, which may have been skipped on this machine
if ! command -v codium >/dev/null 2>&1; then
  echo "codium not found, skipping the extensions. Install VSCodium, then run: install.sh vscodium"
  exit 0
fi

while read -r extension; do
  [ -n "$extension" ] || continue

  # One extension missing from Open VSX must not stop the others
  if ! codium --install-extension "$extension" >/dev/null; then
    echo "Could not install $extension"
  fi
done <~/dotfiles/vscodium/extensions.txt
