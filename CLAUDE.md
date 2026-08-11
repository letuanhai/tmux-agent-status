# AGENTS.md

This file provides guidance to LLM agents when working with code in this repository.

## What this is

A from-scratch, tmux-native replication of `herdr`/`orca`-style agent-status
tracking (those are separate, unrelated apps this user also runs — do not
confuse this repo with them). No daemon, no socket, no new dependency: a
small hook script per agent CLI sets the tmux *pane title* directly via
`tmux select-pane -T`, and stock tmux features (`window-status-format`,
`choose-tree -f`) render/filter on that title.

## Files

- `claude-hook.sh` — Claude Code hook script. Installed via symlink to
  `~/.claude/hooks/tmux-pane-status.sh`. Invoked once per registered hook
  event (see `install.sh`'s `events` list) with the event name as `$1` and
  the hook JSON payload on stdin.
- `pi-extension.ts` — pi agent extension, mirrors the same behavior for the
  `pi` CLI. Installed via symlink to `~/.pi/agent/extensions/tmux-pane-status.ts`.
- `tmux-agent-status.tmux.conf` — the tmux config block. `install.sh` appends a single
  `source-file "<repo>/tmux-agent-status.tmux.conf"` line to `~/.tmux.conf` rather than
  copying the block in, so edits here take effect on the next
  `tmux source-file ~/.tmux.conf` with no reinstall needed.
- `install.sh` / `uninstall.sh` — idempotent installer/uninstaller.

## Architecture: pane title is the single shared state channel

Both hook scripts write a plain-text title of the form
`<icon> <agent-name> <session-summary>` to the pane via `select-pane -T`
(agent name is hardcoded per script — `claude` or `pi`; session summary is
currently just the project dir basename). `allow-set-title` is a per-*pane* tmux option
(not global): on agent start each hook script saves that one pane's current
`allow-set-title` value into a pane user-option (`@orig-allow-set-title`) and
forces it off, so the agent CLI's own OSC title-setting escape sequences
don't race with the hook while it's running; on exit it restores the saved
value (or unsets the pane-level override entirely if there wasn't one, so
the pane falls back to inheriting from window/global). This means other
panes — and panes with no agent running — are untouched. Everything
downstream (status-bar icons, the `choose-tree` filter keybinding) just
reads `#{pane_title}` as plain text/regex; it carries no color or styling of
its own. The `choose-tree` binding's `-F` list format re-derives a colored
icon the same way `window-status-format` does, then strips the leading
`<icon> ` off `#{pane_title}` with `#{s/^\S+\s*//:...}` to show just the
agent name + session summary — not the window/pane name.

Icons: ✦ running (blue), ‼ blocked/needs input (orange), ✘ error (red), ✓ finished (green).
Color styling can only be applied where tmux *renders* the title — in
`window-status-format` / `window-status-current-format` via `#[fg=...]`
directives — never in the title string itself.

Claude Code and pi have different lifecycle hooks and each script implements
its own subagent-filtering so subagent/child sessions never clobber the root
session's pane title:
- Claude Code: hook payload's `agent_id` field is present for subagent-scoped
  events; the script exits early when set. `StopFailure` shows an error icon;
  `Stop` and `SessionStart` show finished/idle icon; `SessionEnd` blanks the title.
- pi: extension checks `ctx.hasUI === true` on `session_start` to identify
  the root/UI session vs. subagent sessions, and tracks state itself
  (`agentActive` / `blockedCount` / `hasError`) across `agent_start` /
  `agent_settled` / custom `tmux-agent-status:blocked` events.
  `session_shutdown` with `reason === "quit"` blanks the title — this is pi's
  only process-exit hook, so it doesn't cover every possible way a pi session
  can end.

  pi has no single equivalent of Claude Code's `StopFailure`, so `hasError` is
  set from three separate signals: `tool_execution_end` with `isError: true`
  (note `isError` is on the handler's *first* arg — the signature is
  `(event, ctx)`), `after_provider_response` on a 401/403/429/5xx status, and
  a `message_end` text heuristic for provider errors that still return HTTP
  200. The error is sticky: it clears on the next `agent_start`, not on
  `agent_settled`, so ✘ survives after a failed turn instead of flashing green
  the moment the agent quiesces (this matches Claude's `StopFailure`, which
  persists until the next event).

## Editing the tmux config block

`install.sh` appends a single `source-file "<repo>/tmux-agent-status.tmux.conf"` line
to `~/.tmux.conf`, guarded by a one-time `grep -qF` check on that exact line
so re-running it is a no-op once installed. Because `~/.tmux.conf` only
*sources* the snippet rather than embedding it, editing `tmux-agent-status.tmux.conf`
and reloading (`tmux source-file ~/.tmux.conf`) is enough — no reinstall
needed. `uninstall.sh` removes that one source-file line via `grep -vF`.

Reload/verify a config change: `tmux source-file ~/.tmux.conf` (errors on bad
syntax, otherwise silent/`"reloaded"` if bound to a keybinding).

## install.sh / uninstall.sh invariants

- Additive only: hook entries are appended to `~/.claude/settings.json`'s
  `hooks` arrays, never replacing or removing pre-existing entries from other
  tools (herdr, orca). Both install and uninstall must preserve this.
- Both scripts must stay idempotent and mirror each other's `events` list
  exactly — if you add/remove a Claude Code hook event in one, update the
  other's `events` array too.
- Valid Claude Code hook event names are constrained by Claude Code's schema
  (PreToolUse, PostToolUse, PostToolUseFailure, PostToolBatch, Notification,
  PermissionRequest, PermissionDenied, UserPromptSubmit, UserPromptExpansion,
  Stop, StopFailure, SubagentStop, PreCompact, PostCompact, SessionStart,
  SessionEnd, TeammateIdle) — don't invent event names.

## Testing changes

No test suite. Verify manually:
1. `./install.sh` twice in a row — second run must produce no duplicate
   entries in `~/.claude/settings.json` or `~/.tmux.conf`.
2. In a tmux pane, run `claude`/`pi`, trigger each state transition, and
   check `tmux display-message -p '#{pane_title}'`.
3. `<prefix> A` (choose-tree filter keybinding) — confirm it only lists panes
   with a running/blocked agent.
4. `./uninstall.sh` then diff `~/.tmux.conf` / `~/.claude/settings.json`
   against a pre-uninstall backup to confirm a clean, exact revert.
