# tmux-mac-mouse

Mouse-first tmux for macOS Terminal.app. Keep `mouse on` (click to switch panes, scroll, drag borders) **and** get the things you expect from a normal Mac terminal:

- **Copy and paste with Cmd+V.** Drag over text and let go: it's on the Mac clipboard. Double-click copies a word (a whole path or URL counts as one word, like in Terminal.app), triple-click a line.
- **Title bar on every pane.** It shows `0 ▸ program`; the active pane's bar is bright blue, the others grey.
- **Click ✕ to close a pane.** You're asked y/n first.
- **Click the label to rename a pane.** Submit an empty name to go back to the program name. Programs can't overwrite the name.
- **Right-click a title bar for a menu:** split right, split below (both in the same folder), rename, zoom, swap, clear, close. A zoomed pane has no title bar, so while zoomed, right-click anywhere in the pane for the same menu (with *Unzoom*).
- **Drag any border or title bar to resize.**
- **Option+K clears just the current pane** (its screen and scrollback). It's also in the right-click menu as *Clear Pane*.

**Outside tmux, nothing changes.** Every feature here only acts inside tmux. In a Terminal.app tab that isn't running tmux, keys, clicks and gestures do exactly what Terminal normally does. New features have to keep it that way.

## Install

```sh
git clone https://github.com/Wintersina/tmux-mac-mouse.git
cd tmux-mac-mouse
./install.sh
```

`install.sh` symlinks `~/.tmux.conf` and three helper scripts in `~/.tmux/` to this repo. It backs up any existing files first, and reloads tmux if you run it inside tmux. To uninstall, delete the symlinks and restore the `.bak-*` files.

### Optional: Cmd+K clears just the current pane, pinch to zoom a pane

Terminal.app keeps Cmd+K for itself and clears the whole window, so tmux never sees the key. `keyremap/` holds a small Swift helper, with no third-party apps. When the front Terminal.app tab is running tmux, it turns plain Cmd+K into Option+K, which tmux uses to clear only the current pane. It also watches trackpad pinches there: **pinch out** zooms the current pane to fill the window, and **pinch in** brings back the grid of panes. In any other tab, Cmd+K and pinches are left alone, so Cmd+K clears the window as Terminal normally does. To tell the tabs apart, the helper asks Terminal for the front tab's tty and checks whether a tmux client is attached to it. If macOS quietly switches its event hook off (after sleep, for example), a 5-second check switches it back on.

```sh
./keyremap/install.sh            # build, install, start at login
./keyremap/install.sh uninstall  # remove
```

macOS asks for two permissions. **Accessibility** (System Settings > Privacy & Security > Accessibility) lets it see keys; the helper retries every ~10 seconds until it's granted, and rebuilding it means granting it again. **Automation > Terminal** is asked for the first time you press Cmd+K in Terminal; it lets the helper ask which tab is in front. Until that is allowed, the helper leaves every key alone. The helper doesn't touch any other app or key.

### Optional: run `ls`, `pwd`, `git status` in Claude Code without spending tokens

`claude/local-cmd.py` is a Claude Code `UserPromptSubmit` hook. When a whole prompt is a simple read-only command, the hook runs it locally in the session's folder and shows you the output. It then blocks the prompt, so nothing goes to the model.

It handles `ls`/`ll`/`la`, `pwd`, `cat`/`head`/`tail`/`wc`, `du`/`df`/`tree`/`stat`/`file`, `grep`/`rg`, `find` (no `-exec`/`-delete`), `which`, `date`/`whoami`/`uname`/`ps`, and read-only `git` (`status`, `log`, `diff`, `show`, `branch`, …). Pipes between those work.

Everything else goes to Claude as normal: sentences (`ls the files and explain them`), unknown commands, writes, and `;`, `&&`, `>`, `$(…)`. An argument must be a flag, a number, or a path that really exists (globs must match), and prompts ending in `?` are treated as questions, so English words don't trigger it. **Start a prompt with a space** to always send it to Claude.

`cd` is deliberately left out. Each hook command is its own process, so a `cd` couldn't stick, and Claude wouldn't know you moved. Use Claude Code's built-in `!cd <dir>`, which really moves the session for you and Claude.

Install:

```sh
mkdir -p ~/.claude/hooks
ln -sf "$PWD/claude/local-cmd.py" ~/.claude/hooks/local-cmd.py
```

Then add this to `~/.claude/settings.json`, merging it with any `hooks` you already have:

```json
"hooks": {
  "UserPromptSubmit": [
    { "hooks": [ { "type": "command", "command": "python3 -I ~/.claude/hooks/local-cmd.py", "timeout": 20 } ] }
  ]
}
```

## Requirements

- macOS (copy uses `pbcopy`)
- For `keyremap/`: Xcode or the Command Line Tools (`swiftc`)
- tmux with clickable `range=control|N` styles. Developed and tested on tmux **3.8a**.

## Tips

- **Hold Fn while dragging** to make Terminal.app do the selecting instead of tmux. This is handy for selecting across panes.
- **Cmd+K is Terminal.app's own shortcut** and clears the whole window; tmux never sees it, so use **Option+K** instead. This needs Terminal > Settings > Profiles > Keyboard > *Use Option as Meta key*. The `prefix k` binding works without it.
- **Cmd+R** in Terminal.app turns mouse reporting off and on.
- A terminal can't use a different font size for one line, so the title bars rely on bold, colour and padding instead. Press **Cmd +** to zoom everything.

## How it works (and the gotchas it works around)

- **Terminal.app has no OSC 52 support,** so the config pipes copies to `pbcopy` (through `scripts/copy.sh`) and turns `set-clipboard` off.
- **Stray clicks used to wipe the clipboard.** Clicking back into Terminal with a tiny drag "copied" an empty selection over what you copied in another app. `copy.sh` skips empty and whitespace-only selections.
- **Cmd+C/Cmd+V never reach tmux.** With the mouse on, tmux owns drag-selection, so the copy happens when you let go of the mouse.
- **The `-no-cancel` copy commands copy nothing** (`copy-pipe-no-cancel`, `copy-selection-no-cancel`) in tmux 3.8a, so every binding uses `copy-pipe-and-cancel`.
- **Mouse copies must leave copy mode.** A pane still in copy mode swallows pasted text as copy-mode keys.
- **Border clicks have no position:** `mouse_x`/`mouse_y` are empty for `MouseDown1Border`. The ✕ and the label are clickable `range=control|N` areas in `pane-border-format` instead. They work in pane borders, and `#{pane_id}` expands to the clicked pane.
- **`confirm-before -t` and `command-prompt -t` take a client** (`#{client_name}`), not a pane.
- **Pane IDs look like `%1`,** which clashes with `command-prompt`'s `%1`/`%%` placeholders for the typed text. The rename script stores the target pane in a global option instead of putting it in the prompt template.

## License

MIT
