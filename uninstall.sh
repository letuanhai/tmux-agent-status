#!/bin/sh
# Removes the agent hooks installed by tmux-agent-status.tmux. Idempotent.
# Removing the plugin itself is TPM's job (<prefix> alt-u), or delete the
# run-shell line from ~/.tmux.conf for a manual install.
set -eu

# 1. Claude Code hook
rm -f ~/.claude/hooks/tmux-pane-status.sh

python3 - <<PY
import json
from pathlib import Path

path = Path.home() / ".claude" / "settings.json"
settings = json.loads(path.read_text(encoding="utf-8"))
hooks = settings.get("hooks", {})

script = str(Path.home() / ".claude" / "hooks" / "tmux-pane-status.sh")
events = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "Stop", "StopFailure"]

for event in events:
    entries = hooks.get(event, [])
    kept = []
    for entry in entries:
        entry_hooks = [
            h for h in entry.get("hooks", [])
            if not (h.get("type") == "command" and h.get("command", "").startswith(f"sh '{script}'"))
        ]
        if entry_hooks:
            entry["hooks"] = entry_hooks
            kept.append(entry)
        # entry dropped entirely if it had no other hooks left
    if kept:
        hooks[event] = kept
    else:
        hooks.pop(event, None)

path.write_text(json.dumps(settings, indent=2) + "\n", encoding="utf-8")
print("cleaned ~/.claude/settings.json")
PY

# 2. pi extension
rm -f ~/.pi/agent/extensions/tmux-pane-status.ts

echo "done — hooks removed; the tmux config stays until you remove the plugin"
