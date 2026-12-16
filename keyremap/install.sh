#!/bin/sh
# Builds CmdKForTmux and runs it at login as a LaunchAgent.
#   ./install.sh            build + install + start
#   ./install.sh uninstall  stop + remove
set -e
label=com.tmux-mac-mouse.cmdk
here=$(cd "$(dirname "$0")" && pwd)
bin="$HOME/.local/bin/CmdKForTmux"
plist="$HOME/Library/LaunchAgents/$label.plist"
log="$HOME/Library/Logs/CmdKForTmux.log"

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
if [ "$1" = uninstall ]; then rm -f "$plist" "$bin"; echo "removed"; exit 0; fi

mkdir -p "$(dirname "$bin")" "$HOME/Library/LaunchAgents"
swiftc -O "$here/CmdKForTmux.swift" -o "$bin"
codesign -s - -f -i "$label" "$bin"
cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$bin</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardErrorPath</key><string>$log</string>
</dict></plist>
PLIST
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "installed: $bin (log: $log)"
echo "If macOS asks, allow CmdKForTmux in System Settings > Privacy & Security > Accessibility."
