#!/bin/sh
# tmux copy-command: put a selection on the Mac clipboard, but only if it has
# real text. A click with a tiny accidental drag, or a double-click on blank
# space, "copies" an empty or whitespace-only selection; without this check
# that would wipe whatever you copied in another app.
f=$(mktemp) || exit 0
cat > "$f"
if grep -q '[^[:space:]]' "$f"; then pbcopy < "$f"; fi
rm -f "$f"
