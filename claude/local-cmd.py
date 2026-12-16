#!/usr/bin/env python3
"""Claude Code UserPromptSubmit hook: run simple local commands without the LLM.

Type `ls`, `pwd`, `git status`, `cat README.md | head` ... at the Claude Code
prompt. If the whole prompt is a read-only command from the allowlist below,
this hook runs it in the session's folder, shows you the output, and blocks the
prompt, so nothing goes to the model and no tokens are spent.

Anything that doesn't look exactly like such a command (an English sentence,
an unknown command, redirection, `;`, `&&`, `$(...)`) passes through to Claude
untouched. Start a prompt with a space to always send it to Claude.
"""
import glob, json, os, re, shlex, shutil, subprocess, sys

ALIASES = {"ll": ["ls", "-lh"], "la": ["ls", "-lah"], "l": ["ls", "-CF"]}

# Commands whose arguments must all be flags or real paths.
PATH_ARGS = {"ls", "cat", "head", "tail", "wc", "du", "df", "tree", "file", "stat",
             "sort", "uniq", "less", "bat"}
# Commands that take no arguments other than flags (or +format for date).
NO_ARGS = {"pwd", "whoami", "date", "uptime", "hostname", "uname", "sw_vers", "id",
           "cal", "ps", "printenv", "env"}
# First non-flag arg is a free-form pattern, the rest must be paths.
PATTERN_ARGS = {"grep", "rg", "egrep", "fgrep"}
GIT_READONLY = {"status", "log", "diff", "branch", "show", "remote", "stash list",
                "tag", "blame", "shortlog", "describe", "rev-parse"}
FORBIDDEN = re.compile(r"[;&<>`]|\$\(|\$\{|\n")
FIND_FORBIDDEN = {"-exec", "-execdir", "-delete", "-ok", "-okdir", "-fprint", "-fls"}
MAX_LINES = 300


def is_flag(a):
    return a.startswith("-") or a.startswith("+")


def is_pathish(a, cwd):
    """A number, or something that really exists (globs must match a file)."""
    if a.isdigit():
        return True
    path = os.path.join(cwd, os.path.expanduser(a))
    if any(c in a for c in "*?["):
        return bool(glob.glob(path))
    return os.path.exists(path)


def segment_ok(argv, cwd):
    if not argv:
        return False
    cmd, args = argv[0], argv[1:]
    if cmd in ALIASES:
        cmd, args = ALIASES[cmd][0], ALIASES[cmd][1:] + args
    if cmd in NO_ARGS:
        return all(is_flag(a) for a in args)
    if cmd in PATH_ARGS:
        return all(is_flag(a) or is_pathish(a, cwd) for a in args)
    if cmd == "which":
        return bool(args) and all(is_flag(a) or shutil.which(a) for a in args)
    if cmd in PATTERN_ARGS:
        rest = [a for a in args if not is_flag(a)]
        return bool(rest) and all(is_pathish(a, cwd) for a in rest[1:])
    if cmd == "find":
        return not FIND_FORBIDDEN.intersection(args) and all(
            is_flag(a) or is_pathish(a, cwd) or (i > 0 and is_flag(args[i - 1]))
            for i, a in enumerate(args))
    if cmd == "git":
        if not args:
            return False
        sub = args[0]
        return sub in GIT_READONLY and all(is_flag(a) or is_pathish(a, cwd) or
                                           re.fullmatch(r"[\w./~^@{}-]+", a) and sub in {"log", "diff", "show", "blame", "branch", "remote", "tag"}
                                           for a in args[1:])
    return False


def main():
    data = json.load(sys.stdin)
    prompt = data.get("prompt", "")
    cwd = data.get("cwd") or os.getcwd()
    if not prompt or prompt[0].isspace() or FORBIDDEN.search(prompt.strip()):
        return
    if prompt.rstrip().endswith("?"):  # a question, not a command
        return
    line = prompt.strip()
    try:
        segments = [shlex.split(s) for s in line.split("|")]
    except ValueError:
        return
    if not all(segment_ok(s, cwd) for s in segments):
        return

    # Expand our aliases in the first word of each segment.
    parts = []
    for s in line.split("|"):
        words = s.strip().split(None, 1)
        if words and words[0] in ALIASES:
            words[0] = " ".join(ALIASES[words[0]])
        parts.append(" ".join(words))
    cmdline = " | ".join(parts)

    env = dict(os.environ, GIT_PAGER="cat", PAGER="cat", TERM="dumb")
    try:
        r = subprocess.run(["/bin/zsh", "-c", cmdline], cwd=cwd, env=env,
                           capture_output=True, text=True, timeout=15)
        out = (r.stdout + r.stderr).rstrip("\n")
        if r.returncode:
            out += f"\n[exit {r.returncode}]"
    except subprocess.TimeoutExpired:
        out = "[timed out after 15s]"
    lines = out.splitlines()
    if len(lines) > MAX_LINES:
        out = "\n".join(lines[:MAX_LINES]) + f"\n… {len(lines) - MAX_LINES} more lines"
    # Claude Code puts a blocked prompt back in the input box and offers no
    # setting to stop that. Inside tmux, press Ctrl+U in this pane the moment
    # this hook exits, to clear the box. No fixed delay: a helper watches for
    # this process to end (set LOCAL_CMD_NO_CLEAR=1 to turn this off).
    pane = os.environ.get("TMUX_PANE")
    if pane and not os.environ.get("LOCAL_CMD_NO_CLEAR"):
        subprocess.Popen(["/bin/sh", "-c",
                          'while kill -0 "$1" 2>/dev/null; do sleep 0.01; done; tmux send-keys -t "$0" C-u',
                          pane, str(os.getpid())],
                         start_new_session=True, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # Just the output. suppressOriginalPrompt drops the "Original prompt:" trailer.
    print(json.dumps({"decision": "block",
                      "reason": out or "(no output)",
                      "hookSpecificOutput": {"hookEventName": "UserPromptSubmit",
                                             "suppressOriginalPrompt": True}}))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass  # never get in the way of a real prompt
    sys.exit(0)
