#!/bin/sh
# Sets the tmux pane title to reflect Claude Code's state + project dir.
# On SessionStart it saves the pane's current allow-set-title and forces it
# off (so Claude Code's own title escape sequences don't fight the icon);
# SessionEnd restores whatever the pane had before.
# Installed by install.sh as ~/.claude/hooks/tmux-pane-status.sh.

[ -n "$TMUX_PANE" ] || exit 0
payload=$(cat)

case "$1" in
  PermissionRequest) icon="⁉" ;;
  UserPromptSubmit|PreToolUse) icon="🌀" ;;
  Stop|StopFailure|SessionStart) icon="✔" ;;
  SessionEnd) icon="" ;;
  *) exit 0 ;;
esac

printf '%s' "$payload" | ICON="$icon" EVENT="$1" PANE="$TMUX_PANE" PWD_FALLBACK="$PWD" python3 -c '
import json, os, subprocess, sys

try:
    data = json.load(sys.stdin)
except Exception:
    data = {}
if data.get("agent_id"):
    sys.exit(0)

icon = os.environ["ICON"]
event = os.environ["EVENT"]
pane = os.environ["PANE"]
cwd = data.get("cwd") or os.environ.get("PWD_FALLBACK") or ""
project = os.path.basename(cwd.rstrip("/")) or cwd

if event == "SessionStart":
    orig = subprocess.run(
        ["tmux", "show-options", "-p", "-t", pane, "-v", "allow-set-title"],
        capture_output=True, text=True,
    ).stdout.strip()
    subprocess.run(["tmux", "set-option", "-p", "-t", pane, "@orig-allow-set-title", orig or "unset"])
    subprocess.run(["tmux", "set-option", "-p", "-t", pane, "allow-set-title", "off"])
elif event == "SessionEnd":
    orig = subprocess.run(
        ["tmux", "show-options", "-p", "-t", pane, "-v", "@orig-allow-set-title"],
        capture_output=True, text=True,
    ).stdout.strip()
    if orig and orig != "unset":
        subprocess.run(["tmux", "set-option", "-p", "-t", pane, "allow-set-title", orig])
    else:
        subprocess.run(["tmux", "set-option", "-up", "-t", pane, "allow-set-title"])
    subprocess.run(["tmux", "set-option", "-up", "-t", pane, "@orig-allow-set-title"])

title = f"{icon} {project}".strip() if project else icon
subprocess.run(["tmux", "select-pane", "-t", pane, "-T", title])
' 2>/dev/null
exit 0
