#!/bin/sh
# Removes the tmux agent-status hooks installed by install.sh. Idempotent.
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

# 3. tmux keybinding
dir=$(cd "$(dirname "$0")" && pwd)
source_line="source-file \"$dir/tmux-agent-status.tmux.conf\""
old_line="source-file \"$dir/tmux.conf.snippet\""
if [ -f ~/.tmux.conf ] && grep -qF -e "$source_line" -e "$old_line" ~/.tmux.conf; then
  grep -vF -e "$source_line" -e "$old_line" ~/.tmux.conf > ~/.tmux.conf.tmp
  mv ~/.tmux.conf.tmp ~/.tmux.conf
  echo "removed source-file line from ~/.tmux.conf"
else
  echo "~/.tmux.conf has no source-file line to remove, skipping"
fi

if command -v tmux >/dev/null 2>&1 && tmux info >/dev/null 2>&1; then
  tmux source-file ~/.tmux.conf
  echo "reloaded tmux config"
fi

echo "done"
