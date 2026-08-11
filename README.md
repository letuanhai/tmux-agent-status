# tmux-agent-status

See at a glance which tmux window has an agent working, waiting on you, or done.

Each agent CLI writes its state into the tmux **pane title** from a hook, and
stock tmux renders it: an icon in the window status bar, plus a `choose-tree`
filter that lists only panes with an agent in them.

| Icon | Meaning |
|------|---------|
| ✦ blue | agent running |
| ‼ orange | blocked — needs your input |
| ✘ red | error |
| ✓ green | finished / idle |

Supported agents: [Claude Code](https://claude.com/claude-code) and `pi`.
No daemon, no socket, no extra dependency — the agent's own hooks push the
state, so the status bar is exact and updates instantly instead of being polled.

Requires tmux >= 3.2.

## Install

### TPM ([tmux plugin manager](https://github.com/tmux-plugins/tpm))

Add to `~/.tmux.conf`:

```tmux
set -g @plugin 'lth/tmux-agent-status'
```

Then `<prefix> I` to fetch and load it.

### Manual

Clone the repo and add this to the **bottom** of `~/.tmux.conf`:

```tmux
run-shell "/path/to/tmux-agent-status/tmux-agent-status.tmux"
```

Reload with `tmux source-file ~/.tmux.conf`.

Either way, the plugin script installs the agent hooks on first load: it links
`claude-hook.sh` into `~/.claude/hooks/` and registers it in
`~/.claude/settings.json` (only if `~/.claude` exists), and links
`pi-extension.ts` into `~/.pi/agent/extensions/` (only if `~/.pi/agent` exists).
Existing hook entries from other tools are left alone. Restart your agent CLI
afterwards to pick them up.

## Usage

- The window status bar shows the icon for each window's active pane.
- `<prefix> M-s` opens `choose-tree` filtered to panes with an agent.

## Options

Set these *before* the plugin is loaded:

```tmux
set -g @agent-status-key 'M-a'    # key for the filtered choose-tree (default: M-s)
set -g @agent-status-tabs 'off'   # don't touch the window status bar (default: on)
```

## Uninstall

`<prefix> alt-u` in TPM (or drop the `run-shell` line), then run `./uninstall.sh`
to remove the Claude Code hook and pi extension.

## Notes

Your `window-status-format` / `window-status-current-format` are not replaced:
each is stashed verbatim in `@agent-status-base-<option>` and the option is set
to a wrapper that references it, right-strips it, and appends the icon. Re-runs
are idempotent, and `@agent-status-tabs off` puts the original back. Load the
plugin *after* your own status-bar settings, since it reads them.

## License

MIT — see [LICENSE](LICENSE).
