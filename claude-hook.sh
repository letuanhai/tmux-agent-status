#!/bin/sh
# Sets the tmux pane title to reflect Claude Code's state, agent name, and
# session summary (currently the project dir).
# On SessionStart it saves the pane's current allow-set-title and forces it
# off (so Claude Code's own title escape sequences don't fight the icon);
# SessionEnd restores whatever the pane had before.
# Installed by install.sh as ~/.claude/hooks/tmux-pane-status.sh.

[ -n "$TMUX_PANE" ] || exit 0
payload=$(cat)

case "$1" in
  PermissionRequest) icon="‼" ;;
  UserPromptSubmit|PreToolUse) icon="✦" ;;
  StopFailure) icon="✘" ;;
  Stop|SessionStart) icon="✓" ;;
  SessionEnd) icon="" ;;
  *) exit 0 ;;
esac

# Debug: uncomment to log every event + payload
# echo "event: $1 in pane: $TMUX_PANE" >> ~/dev/ag-skills/tmux-agent-status/claude-hook.log
# printf '%s\n' "$payload" >> ~/dev/ag-skills/tmux-agent-status/claude-hook.log

printf '%s' "$payload" | ICON="$icon" EVENT="$1" PANE="$TMUX_PANE" PWD_FALLBACK="$PWD" python3 -c '
import json, os, subprocess, sys

try:
    data = json.load(sys.stdin)
except Exception:
    data = {}
# Not update for subagents
if data.get("agent_id"):
    sys.exit(0)

icon = os.environ["ICON"]
event = os.environ["EVENT"]
pane = os.environ["PANE"]
cwd = data.get("cwd") or os.environ.get("PWD_FALLBACK") or ""
summary = os.path.basename(cwd.rstrip("/")) or cwd

# StopFailure carries an "error" key; surface it in the title. Coerced to str
# because it is not guaranteed to be one, and flattened/clipped so a long or
# multi-line error cannot blow out the status bar.
if event == "StopFailure" and data.get("error"):
    err = " ".join(str(data["error"]).split())
    summary = f"{summary} error {err[:60]}".strip()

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

# No icon means SessionEnd: blank the title entirely.
title = f"{icon} claude {summary}".rstrip() if icon else ""
subprocess.run(["tmux", "select-pane", "-t", pane, "-T", title])
' 2>/dev/null
exit 0
