# tmux-agent-status

Shows which tmux window has an agent running, waiting for input, or done.

Each agent CLI writes its state to the tmux **pane title** from a hook. tmux
then renders it: an icon in the window status bar, and a `choose-tree` filter
that lists only panes with an agent.

| Icon | Meaning |
|------|---------|
| ✦ blue | agent running |
| ‼ orange | blocked, needs input |
| ✘ red | error |
| ✓ green | finished / idle |

Supports Claude Code and `pi`. There is no daemon, socket, or extra dependency.
The agent hooks push each state change, so nothing is polled.

Requires tmux 3.2 or newer.

## Install

### TPM ([tmux plugin manager](https://github.com/tmux-plugins/tpm))

Add to `~/.tmux.conf`:

```tmux
set -g @plugin 'letuanhai/tmux-agent-status'
```

Then press `<prefix> I` to fetch and load it.

### Manual

Clone the repo and add this to the **bottom** of `~/.tmux.conf`:

```tmux
run-shell "/path/to/tmux-agent-status/tmux-agent-status.tmux"
```

Reload with `tmux source-file ~/.tmux.conf`.

Either way, the plugin installs the agent hooks the first time it runs:

- If `~/.claude` exists, it links `claude-hook.sh` into `~/.claude/hooks/` and
  registers it in `~/.claude/settings.json`.
- If `~/.pi/agent` exists, it links `pi-extension.ts` into
  `~/.pi/agent/extensions/`.

Hook entries from other tools are left alone. Restart your agent CLI to pick up
the new hooks.

## Usage

- The window status bar shows an icon for each window's active pane.
- `<prefix> M-s` opens `choose-tree`, filtered to panes with an agent.

## Options

Set these before the plugin is loaded:

```tmux
set -g @agent-status-key 'M-a'    # key for the filtered choose-tree (default: M-s)
set -g @agent-status-tabs 'off'   # leave the window status bar alone (default: on)
```

## Uninstall

Press `<prefix> alt-u` in TPM, or remove the `run-shell` line. Then run
`./uninstall.sh` to remove the Claude Code hook and the pi extension.

## Notes

The plugin does not replace your `window-status-format` or
`window-status-current-format`. It copies each one to
`@agent-status-base-<option>`, then sets the option to a wrapper that reads the
copy, strips trailing spaces, and adds the icon. Running it again changes
nothing, and `@agent-status-tabs off` puts the original back.

Load the plugin after your own status bar settings, since it reads them.

## License

MIT, see [LICENSE](LICENSE).
