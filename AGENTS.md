# AGENTS.md

This file provides guidance to LLM agents when working with code in this repository.

## What this is

A tmux-native version of the agent-status tracking that `herdr`/`orca` do.
Those are separate, unrelated apps this user also runs; do not confuse this
repo with them. There is no daemon, socket, or new dependency. A small hook
script per agent CLI sets the tmux *pane title* with `tmux select-pane -T`, and
stock tmux features (`window-status-format`, `choose-tree -f`) render and filter
on that title.

## Files

- `claude-hook.sh`: Claude Code hook script. Installed as a symlink at
  `~/.claude/hooks/tmux-pane-status.sh`. Called once per registered hook event
  (see the `events` list in `tmux-agent-status.tmux`) with the event name as
  `$1` and the hook JSON payload on stdin.
- `pi-extension.ts`: pi agent extension. Same behavior for the `pi` CLI.
  Installed as a symlink at `~/.pi/agent/extensions/tmux-pane-status.ts`.
- `tmux-agent-status.tmux`: the TPM plugin entry point (executable bash). tmux
  runs it on every config load. It installs the two agent hooks if they are not
  there yet, then applies the keybinding and status bar formats with
  `tmux bind-key` and `tmux set-option`.
- `uninstall.sh`: removes the agent hooks. It does not touch the tmux config;
  that is TPM's `<prefix> alt-u`, or deleting the `run-shell` line.
- `README.md`: user-facing install and usage docs.

## Architecture: the pane title is the only shared state

Both hook scripts write a plain-text title of the form
`<icon> <agent-name> <session-summary>` to the pane with `select-pane -T`. The
agent name is hardcoded per script (`claude` or `pi`), and the session summary
is currently just the project dir basename.

`allow-set-title` is a per-*pane* option, not a global one. On agent start each
hook script saves that pane's current `allow-set-title` value into a pane user
option (`@orig-allow-set-title`) and forces it off, so the agent CLI's own OSC
title escape sequences do not race with the hook while it runs. On exit it
restores the saved value, or unsets the pane-level override if there was none,
so the pane goes back to inheriting from window/global. Other panes, and panes
with no agent, are left alone.

Everything downstream (status bar icons, the `choose-tree` filter keybinding)
reads `#{pane_title}` as plain text or regex. The title carries no color or
styling of its own. The `choose-tree` binding's `-F` list format derives the
colored icon the same way `window-status-format` does, then strips the leading
`<icon> ` off `#{pane_title}` with `#{s/^[^ ]+ [^ ]+ ?//:...}`, so the list shows the
agent name and session summary instead of the window/pane name. Use POSIX
bracket classes, not `\S`: macOS tmux is built against the system regex, which
has no `\S`, and the substitution silently matches nothing there.

Icons: ✦ running (blue), ‼ blocked/needs input (orange), ✘ error (red),
✓ finished (green). Color can only be applied where tmux *renders* the title,
that is in `window-status-format` / `window-status-current-format` via
`#[fg=...]` directives. Never put color in the title string itself.

Claude Code and pi have different lifecycle hooks, and each script filters out
subagents so child sessions never overwrite the root session's pane title:

- Claude Code: the hook payload has an `agent_id` field on subagent-scoped
  events, and the script exits early when it is set. `StopFailure` shows the
  error icon, `Stop` and `SessionStart` show the finished/idle icon, and
  `SessionEnd` clears the icon.
- pi: the extension checks `ctx.hasUI === true` on `session_start` to tell the
  root/UI session from subagent sessions, and tracks state itself
  (`agentActive` / `blockedCount` / `hasError`) across `agent_start`,
  `agent_settled`, and the custom `tmux-agent-status:blocked` event.
  `session_shutdown` with `reason === "quit"` clears the icon. That is pi's only
  process-exit hook, so it does not cover every way a pi session can end.

  pi has no direct equivalent of Claude Code's `StopFailure`, so `hasError` is
  set from three separate signals: `tool_execution_end` with `isError: true`
  (`isError` is on the handler's *first* arg, the signature is `(event, ctx)`),
  `after_provider_response` with a 401/403/429/5xx status, and a `message_end`
  text heuristic for provider errors that still return HTTP 200. The error is
  sticky: it clears on the next `agent_start`, not on `agent_settled`, so ✘
  stays visible after a failed turn instead of flashing green as soon as the
  agent goes idle. This matches Claude's `StopFailure`, which also persists
  until the next event.

## Editing the plugin script

`~/.tmux.conf` only *runs* the plugin, via
`run-shell "<repo>/tmux-agent-status.tmux"` or TPM's equivalent. So editing
`tmux-agent-status.tmux` and reloading with `tmux source-file ~/.tmux.conf` is
enough. There is nothing to reinstall.

The format strings are bash strings, not tmux config strings. Write `\1` and
other backslashes literally (single-quoted, no tmux double-quote unescaping),
and pass them as separate argv entries instead of escaping spaces. The `icon()` helper builds
the four-way nested `#{?#{m:...}}` conditional. Its argument is the `#[...]`
directive to reset with after the icon: `fg=default` in the choose-tree `-F`
string, `default` in the window formats.

The window formats are not overwritten. Each of `window-status-format` and
`window-status-current-format` is copied verbatim into
`@agent-status-base-<option>`, and the option itself is set to:

    #{s/ +$//:#{E:@agent-status-base-<option>}}#{E:@agent-status-icon}

Why it looks like that:

- `E:` is required. tmux expands a format once, so a plain
  `#{@agent-status-icon}` would paste the conditional in as literal text.
- The base is referenced through an option instead of being inlined into the
  `#{s/...}` argument, because a `#F` inside that argument makes tmux expand the
  whole substitution to an empty string.
- `#{s/ +$//:...}` strips trailing spaces from the expanded base, since window
  names can end in a space and the stock formats add one. That leaves the icon's
  own padding as the only spacing. Every `icon()` branch is `<icon> `, with the
  icon flush against the window name, and the no-agent branch is a single space,
  so the trailing separator is there either way.
- Any value that is not exactly the wrapper is treated as the user's format and
  copied again, so this still works when the user changes their format and
  reloads. `@agent-status-tabs off` restores the base and unsets it.
- The plugin has to load after the user's own `window-status-format` settings,
  because it reads them.

To reload and check a config change: `tmux source-file ~/.tmux.conf`. It errors
on bad syntax and is otherwise silent.

## Install invariants

- Additive only. Hook entries are appended to the `hooks` arrays in
  `~/.claude/settings.json`, never replacing or removing entries from other
  tools (herdr, orca). Install and uninstall both have to preserve this.
- `tmux-agent-status.tmux` runs on *every* tmux config load, so the install step
  has to stay cheap and idempotent. It is skipped when the symlink already
  exists, and when the agent's config dir does not exist.
- It and `uninstall.sh` must have the same `events` list. If you add or remove
  a Claude Code hook event in one, update the other.
- The script requires tmux 3.2 or newer (`#{p6:}` padding, `#{m/r:}`). On older
  tmux it shows a `display-message` and exits 0 instead of erroring.
- Claude Code's schema constrains the valid hook event names (PreToolUse,
  PostToolUse, PostToolUseFailure, PostToolBatch, Notification,
  PermissionRequest, PermissionDenied, UserPromptSubmit, UserPromptExpansion,
  Stop, StopFailure, SubagentStop, PreCompact, PostCompact, SessionStart,
  SessionEnd, TeammateIdle). Do not invent event names.

## Testing changes

No test suite. Verify manually:

1. Run `./tmux-agent-status.tmux` twice. The second run must not error or add
   duplicate entries to `~/.claude/settings.json`.
2. In a tmux pane, run `claude`/`pi`, trigger each state transition, and check
   `tmux display-message -p '#{pane_title}'`.
3. Press `<prefix> M-s` (the choose-tree filter keybinding) and confirm it only
   lists panes with a running or blocked agent.
4. Run `tmux source-file ~/.tmux.conf` twice. `window-status-format` must end up
   as the wrapper exactly once, and `@agent-status-tabs off` must restore the
   user's original format byte for byte.
5. Run `./uninstall.sh`, then diff `~/.claude/settings.json` against a
   pre-uninstall backup to confirm an exact revert.
