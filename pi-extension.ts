// Sets the tmux pane title to reflect pi's agent state, agent name, and
// session summary (currently the project dir). This is the sole writer of
// the pane title — the pane's own allow-set-title is forced off on
// session_start and restored on quit so pi's own title escape sequences
// don't fight the icon while it's running.
// Installed by install.sh as ~/.pi/agent/extensions/tmux-pane-status.ts.
// @ts-nocheck

import { execFile, execFileSync } from "node:child_process";
import { basename } from "node:path";

function setTitle(icon: string): void {
  const pane = process.env.TMUX_PANE;
  if (!pane) return;
  const summary = basename(process.cwd()) || process.cwd();
  // Empty icon means the session ended: blank the title entirely.
  const title = icon ? `${icon} pi ${summary}`.trim() : "";
  execFile("tmux", ["select-pane", "-t", pane, "-T", title]);
}

// Disables the pane's own title-setting escape sequences while pi owns the
// title, saving whatever the pane had so it can be restored on exit.
function disablePaneTitleEscapes(pane: string): void {
  let orig = "";
  try {
    orig = execFileSync(
      "tmux",
      ["show-options", "-p", "-t", pane, "-v", "allow-set-title"],
      { encoding: "utf8", stdio: ["pipe", "pipe", "ignore"] },
    ).trim();
  } catch {
    // Option not set; proceed with empty value
  }
  execFileSync("tmux", ["set-option", "-p", "-t", pane, "@orig-allow-set-title", orig || "unset"]);
  execFileSync("tmux", ["set-option", "-p", "-t", pane, "allow-set-title", "off"]);
}

function restorePaneTitleEscapes(pane: string): void {
  let orig = "";
  try {
    orig = execFileSync(
      "tmux",
      ["show-options", "-p", "-t", pane, "-v", "@orig-allow-set-title"],
      { encoding: "utf8", stdio: ["pipe", "pipe", "ignore"] },
    ).trim();
  } catch {
    // Option not set; proceed with empty value
  }
  if (orig && orig !== "unset") {
    execFileSync("tmux", ["set-option", "-p", "-t", pane, "allow-set-title", orig]);
  } else {
    execFileSync("tmux", ["set-option", "-up", "-t", pane, "allow-set-title"]);
  }
  execFileSync("tmux", ["set-option", "-up", "-t", pane, "@orig-allow-set-title"]);
}

type AgentState = "working" | "blocked" | "idle" | "error";

const ICONS: Record<AgentState, string> = {
  working: "✦",
  blocked: "‼",
  error: "✘",
  idle: "✓",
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
  let hasError = false;
  let lastState: AgentState | undefined;
  let rootSession = false;

  function desiredState(): AgentState {
    if (hasError) return "error";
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

  // Track tool execution errors.
  pi.on("tool_execution_end", (event) => {
    if (!rootSession || !event?.isError) return;
    hasError = true;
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
    hasError = false;
    publishState();
  });

  pi.on("agent_settled", (_event, ctx) => {
    if (!rootSession || ctx?.isIdle?.() !== true) return;
    agentActive = false;
    publishState();
  });

  // Catch provider-level failures (rate limits, auth errors, server errors).
  pi.on("after_provider_response", (event) => {
    if (!rootSession) return;
    if (event.status === 429 || event.status >= 500 || event.status === 401 || event.status === 403) {
      hasError = true;
      publishState();
    }
  });

  // Catch content-level errors (model overloaded, etc.) that return HTTP 200.
  pi.on("message_end", (event) => {
    if (!rootSession || event.message?.role !== "assistant") return;
    const text = (event.message.content ?? []).map((c: any) => c.text ?? "").join("");
    if (text.length > 0 && text.length < 2000 && /(rate limit|overloaded|capacity|unavailable|try again|error code)/i.test(text)) {
      hasError = true;
      publishState();
    }
  });

  pi.on("session_shutdown", (event) => {
    if (event.reason !== "quit") return;
    const pane = process.env.TMUX_PANE;
    if (pane) restorePaneTitleEscapes(pane);
    setTitle("");
  });
}
