#!/bin/sh
# Installs tmux-mac-mouse by symlinking into your home directory:
#   ~/.tmux.conf             -> tmux.conf
#   ~/.tmux/close-button.sh  -> scripts/close-button.sh
#   ~/.tmux/rename-pane.sh   -> scripts/rename-pane.sh
#   ~/.tmux/copy.sh          -> scripts/copy.sh
# Existing files are moved aside to *.bak-<timestamp> first.
set -e
here=$(cd "$(dirname "$0")" && pwd)
stamp=$(date +%Y%m%d%H%M%S)

link() { # link SRC DEST
  if [ -e "$2" ] || [ -L "$2" ]; then
    if [ "$(readlink "$2")" = "$1" ]; then echo "ok      $2"; return; fi
    mv "$2" "$2.bak-$stamp"; echo "backup  $2 -> $2.bak-$stamp"
  fi
  ln -s "$1" "$2"; echo "linked  $2 -> $1"
}

mkdir -p "$HOME/.tmux"
chmod +x "$here"/scripts/*.sh
link "$here/tmux.conf"               "$HOME/.tmux.conf"
link "$here/scripts/close-button.sh" "$HOME/.tmux/close-button.sh"
link "$here/scripts/rename-pane.sh"  "$HOME/.tmux/rename-pane.sh"
link "$here/scripts/copy.sh"         "$HOME/.tmux/copy.sh"

if [ -n "$TMUX" ]; then tmux source-file "$HOME/.tmux.conf" && echo "reloaded running tmux"; fi
