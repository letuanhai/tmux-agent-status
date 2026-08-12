#!/usr/bin/env bash
# TPM entry point. Run by tmux on config load: installs the agent hooks (once)
# and applies the status-bar formats + choose-tree keybinding.
set -eu

dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# #{p6:...} padding and #{m/r:...} regex matching need tmux >= 3.2.
version=$(tmux -V | grep -oE '[0-9]+\.[0-9]+' | head -n1)
if [ "$(printf '3.2\n%s\n' "$version" | sort -V | head -n1)" != 3.2 ]; then
  tmux display-message "tmux-agent-status: requires tmux >= 3.2 (found $(tmux -V))"
  exit 0
fi

# --- 1. Claude Code hook -----------------------------------------------------
hook=~/.claude/hooks/tmux-pane-status.sh
if [ -d ~/.claude ] && [ ! -e "$hook" ]; then
  mkdir -p ~/.claude/hooks
  ln -sf "$dir/claude-hook.sh" "$hook"
  chmod +x "$dir/claude-hook.sh"
  command -v python3 >/dev/null 2>&1 && python3 - <<'PY'
import json
from pathlib import Path

path = Path.home() / ".claude" / "settings.json"
settings = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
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
PY
fi

# --- 2. pi extension ---------------------------------------------------------
ext=~/.pi/agent/extensions/tmux-pane-status.ts
if [ -d ~/.pi/agent ] && [ ! -e "$ext" ]; then
  mkdir -p ~/.pi/agent/extensions
  ln -sf "$dir/pi-extension.ts" "$ext"
fi

# --- 3. tmux config ----------------------------------------------------------
# allow-set-title is toggled off per-pane by the hook scripts themselves while
# an agent owns that pane's title, and restored on exit. See claude-hook.sh /
# pi-extension.ts.

opt() { v=$(tmux show-option -gqv "$1"); printf '%s' "${v:-$2}"; }

# Icon derived from the pane title's leading character, colored per state:
# ✦ running = blue, ‼ blocked/needs input = orange, ✘ error = red, ✓ finished = green.
# Every branch is padded to "<icon> " (and to " " when there's no agent) so the
# trailing separator is there either way; the padding sits *before* the `#[...]`
# reset in $1, keeping it inside the current window's highlight.
icon() {
  printf '#{?#{m:✦*,#{pane_title}},#[fg=blue]✦ #[%s],#{?#{m:‼*,#{pane_title}},#[fg=colour208]‼ #[%s],#{?#{m:✘*,#{pane_title}},#[fg=red]✘ #[%s],#{?#{m:✓*,#{pane_title}},#[fg=green]✓ #[%s], }}}}' "$1" "$1" "$1" "$1"
}

# Show only panes with an agent running in them; list entries show the colored
# icon plus the pane title's agent name + session summary (no window/pane name).
# The agent name is column-padded here with #{p6:...} rather than in the hook
# scripts, so the titles they write stay compact and no script needs to know the
# longest agent name. Bump the 6 if an agent name longer than "claude" shows up.
tmux bind-key -N 'Show panes with an agent running' "$(opt @agent-status-key M-s)" choose-tree -Zf \
  '#{m/r:✦|‼|✘|✓,#{pane_title}}' \
  -F "$(icon fg=default)#{p6:#{s/^[^ ]+ ([^ ]+).*/\1/:#{pane_title}}}|#{s/^[^ ]+ [^ ]+ ?//:#{pane_title}}"

# Agent status icon per window, based on its active pane's title. The user's own
# format is kept verbatim in @agent-status-base-<option> and referenced from the
# wrapper below, so we never overwrite it and re-running is idempotent; the
# wrapper right-strips it (window names can end in a space) before the icon,
# which carries its own padding.
tmux set-option -g @agent-status-icon "$(icon default)"
tabs=$(opt @agent-status-tabs on)
for o in window-status-format window-status-current-format; do
  base="@agent-status-base-$o"
  wrapped='#{s/ +$//:#{E:'"$base"'}}#{E:@agent-status-icon}'
  fmt=$(tmux show-option -gv "$o")
  # anything that isn't our wrapper is the user's format, so (re)capture it
  [ "$fmt" = "$wrapped" ] || tmux set-option -g "$base" "$fmt"
  if [ "$tabs" = on ]; then
    tmux set-option -gq "$o" "$wrapped"
  elif [ "$fmt" = "$wrapped" ]; then
    tmux set-option -gq "$o" "$(tmux show-option -gqv "$base")"
    tmux set-option -gqu "$base"
  fi
done
