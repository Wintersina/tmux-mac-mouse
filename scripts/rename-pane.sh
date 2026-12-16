#!/bin/sh
# Run by tmux when a pane's title-bar label is clicked: rename-pane.sh PANE_ID CLIENT
# Prompts for a name and stores it in the pane's @name option.
# An empty name clears it, so the title falls back to the running program.
# The pane ID (e.g. %1) must not appear in the prompt template, where %1 means
# "the typed text", so it is parked in the global @rename_target option.
if [ "$1" = --apply ]; then
  target=$(tmux show -gv @rename_target); value=$(tmux show -gv @rename_value)
  if [ -z "$value" ]; then tmux set -pu -t "$target" @name
  else tmux set -p -t "$target" @name "$value"; fi
  exit 0
fi
tmux set -g @rename_target "$1"
cur=$(tmux show -pqv -t "$1" @name)
tmux command-prompt ${2:+-t "$2"} -I "$cur" -p "Name for this pane:" \
  "set -g @rename_value '%%' ; run-shell -b '~/.tmux/rename-pane.sh --apply'"
