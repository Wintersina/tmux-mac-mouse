#!/bin/sh
# Run by tmux when the × in a pane's title bar is clicked:
#   close-button.sh PANE_ID COMMAND CLIENT
# Asks y/n on the clicking client's status line, then closes the pane.
[ -f ~/.tmux/close-debug ] && echo "$(date +%T) close-click pane=$1 cmd=$2 client=$3" >> ~/.tmux/close-debug.log
[ -n "$1" ] || exit 0
tmux confirm-before ${3:+-t "$3"} -p "Close pane running $2? (y/n)" "kill-pane -t $1"
