// Sets the tmux pane title to reflect pi's agent state + project dir. This is
// the sole writer of the pane title — allow-set-title is turned off in
// tmux.conf.snippet so pi's own title escape sequences are ignored.
// Installed by install.sh as ~/.pi/agent/extensions/tmux-pane-status.ts.
// @ts-nocheck

import { execFile } from "node:child_process";
import { basename } from "node:path";

function setTitle(icon: string): void {
  const pane = process.env.TMUX_PANE;
  if (!pane) return;
  const project = basename(process.cwd()) || process.cwd();
  execFile("tmux", ["select-pane", "-t", pane, "-T", `${icon} ${project}`]);
}

type AgentState = "working" | "blocked" | "idle";

const ICONS: Record<AgentState, string> = {
  working: "🌀",
  blocked: "⁉",
  idle: "✔",
};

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

  pi.events.on("herdr:blocked", (data) => {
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
    setTitle("");
  });
}
