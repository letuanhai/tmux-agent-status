#!/bin/sh
# Sets the tmux pane title to reflect Claude Code's state + project dir.
# This is the sole writer of the pane title — allow-set-title is turned off
# in tmux.conf.snippet so Claude Code's own title escape sequences are ignored.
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

printf '%s' "$payload" | ICON="$icon" PANE="$TMUX_PANE" PWD_FALLBACK="$PWD" python3 -c '
import json, os, subprocess, sys

try:
    data = json.load(sys.stdin)
except Exception:
    data = {}
if data.get("agent_id"):
    sys.exit(0)

icon = os.environ["ICON"]
pane = os.environ["PANE"]
cwd = data.get("cwd") or os.environ.get("PWD_FALLBACK") or ""
project = os.path.basename(cwd.rstrip("/")) or cwd

title = f"{icon} {project}".strip() if project else icon
subprocess.run(["tmux", "select-pane", "-t", pane, "-T", title])
' 2>/dev/null
exit 0
