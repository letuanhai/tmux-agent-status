#!/bin/sh
# Installs the tmux agent-status hooks. Idempotent: safe to re-run.
set -eu

dir=$(cd "$(dirname "$0")" && pwd)

# 1. Claude Code hook
mkdir -p ~/.claude/hooks
ln -sf "$dir/claude-hook.sh" ~/.claude/hooks/tmux-pane-status.sh
chmod +x "$dir/claude-hook.sh"

python3 - <<PY
import json
from pathlib import Path

path = Path.home() / ".claude" / "settings.json"
settings = json.loads(path.read_text(encoding="utf-8"))
hooks = settings.setdefault("hooks", {})

script = str(Path.home() / ".claude" / "hooks" / "tmux-pane-status.sh")
events = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "Stop", "StopFailure"]

for event in events:
    command = f"sh '{script}' {event}"
    entries = hooks.setdefault(event, [])
    already = any(
        h.get("type") == "command" and h.get("command") == command
        for entry in entries
        for h in entry.get("hooks", [])
    )
    if already:
        continue
    entries.append({"matcher": "*", "hooks": [{"type": "command", "command": command, "timeout": 10}]})

path.write_text(json.dumps(settings, indent=2) + "\n", encoding="utf-8")
print("updated ~/.claude/settings.json")
PY

# 2. pi extension
mkdir -p ~/.pi/agent/extensions
ln -sf "$dir/pi-extension.ts" ~/.pi/agent/extensions/tmux-pane-status.ts

# 3. tmux keybinding
source_line="source-file \"$dir/tmux.conf.snippet\""
if ! grep -qF "$source_line" ~/.tmux.conf 2>/dev/null; then
  printf '\n%s\n' "$source_line" >> ~/.tmux.conf
  echo "added source-file line to ~/.tmux.conf"
else
  echo "~/.tmux.conf already sources tmux.conf.snippet, skipping"
fi

if command -v tmux >/dev/null 2>&1 && tmux info >/dev/null 2>&1; then
  tmux source-file ~/.tmux.conf
  echo "reloaded tmux config"
fi

echo "done"
