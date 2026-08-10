// Sets the tmux pane title to reflect pi's agent state + project dir. This is
// the sole writer of the pane title — the pane's own allow-set-title is
// forced off on session_start and restored on quit so pi's own title escape
// sequences don't fight the icon while it's running.
// Installed by install.sh as ~/.pi/agent/extensions/tmux-pane-status.ts.
// @ts-nocheck

import { execFile, execFileSync } from "node:child_process";
import { basename } from "node:path";

function setTitle(icon: string): void {
  const pane = process.env.TMUX_PANE;
  if (!pane) return;
  const project = basename(process.cwd()) || process.cwd();
  execFile("tmux", ["select-pane", "-t", pane, "-T", `${icon} ${project}`]);
}

// Disables the pane's own title-setting escape sequences while pi owns the
// title, saving whatever the pane had so it can be restored on exit.
function disablePaneTitleEscapes(pane: string): void {
  const orig = execFileSync(
    "tmux",
    ["show-options", "-p", "-t", pane, "-v", "allow-set-title"],
    { encoding: "utf8" },
  ).trim();
  execFileSync("tmux", ["set-option", "-p", "-t", pane, "@orig-allow-set-title", orig || "unset"]);
  execFileSync("tmux", ["set-option", "-p", "-t", pane, "allow-set-title", "off"]);
}

function restorePaneTitleEscapes(pane: string): void {
  const orig = execFileSync(
    "tmux",
    ["show-options", "-p", "-t", pane, "-v", "@orig-allow-set-title"],
    { encoding: "utf8" },
  ).trim();
  if (orig && orig !== "unset") {
    execFileSync("tmux", ["set-option", "-p", "-t", pane, "allow-set-title", orig]);
  } else {
    execFileSync("tmux", ["set-option", "-up", "-t", pane, "allow-set-title"]);
  }
  execFileSync("tmux", ["set-option", "-up", "-t", pane, "@orig-allow-set-title"]);
}

type AgentState = "working" | "blocked" | "idle";

const ICONS: Record<AgentState, string> = {
  working: "⣿",
  blocked: "‼",
  idle: "▓",
};

// Wrap ctx.ui dialogs so any confirm/select/input/editor call during
// an agent turn emits blocked/unblocked events automatically.
function wrapUiDialogs(ctx: any, pi: any, rootSession: () => boolean): void {
  const ui = ctx?.ui;
  if (!ui || ui.__tmuxBlockedWrapped) return;
  ui.__tmuxBlockedWrapped = true;

  for (const method of ["confirm", "select", "input", "editor"] as const) {
    const original = ui[method];
    if (typeof original !== "function") continue;
    ui[method] = async function (...args: any[]) {
      if (!rootSession()) return original.apply(this, args);
      pi.events.emit("tmux-agent-status:blocked", { active: true, label: method });
      try {
        return await original.apply(this, args);
      } finally {
        pi.events.emit("tmux-agent-status:blocked", { active: false });
      }
    };
  }
}

export default function (pi) {
  if (!process.env.TMUX_PANE) {
    return;
  }

  let agentActive = false;
  let blockedCount = 0;
  let lastState: AgentState | undefined;
  let rootSession = false;

  function desiredState(): AgentState {
    if (blockedCount > 0) return "blocked";
    if (agentActive) return "working";
    return "idle";
  }

  function publishState(force = false): void {
    const next = desiredState();
    if (!force && next === lastState) return;
    lastState = next;
    setTitle(ICONS[next]);
  }

  // Listen for blocked events from other extensions (and self).
  pi.events.on("tmux-agent-status:blocked", (data) => {
    if (!rootSession) return;
    if (!data?.active) {
      blockedCount = Math.max(0, blockedCount - 1);
    } else {
      blockedCount += 1;
    }
    publishState();
  });

  pi.on("session_start", (_event, ctx) => {
    if (ctx?.hasUI !== true) return;
    rootSession = true;
    const pane = process.env.TMUX_PANE;
    if (pane) disablePaneTitleEscapes(pane);
    wrapUiDialogs(ctx, pi, () => rootSession);
    agentActive = ctx?.isIdle?.() === false;
    publishState(true);
  });

  pi.on("agent_start", () => {
    if (!rootSession) return;
    agentActive = true;
    publishState();
  });

  pi.on("agent_settled", (_event, ctx) => {
    if (!rootSession || ctx?.isIdle?.() !== true) return;
    agentActive = false;
    publishState();
  });

  pi.on("session_shutdown", (event) => {
    if (event.reason !== "quit") return;
    const pane = process.env.TMUX_PANE;
    if (pane) restorePaneTitleEscapes(pane);
    setTitle("");
  });
}
