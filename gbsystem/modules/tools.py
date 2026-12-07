"""Tools: run any gb-* skill's tool from the dashboard with one click.

Same commands as `python -m gbsystem.cli` and the /gb-* skills in Claude Code.
Orders are not sent from here: use the Send buttons in Order execution.
"""
from __future__ import annotations

import time

from .base import Module, form, kv

TOOLS = {
    "Scan setups (gb-scanner)": "scanner",
    "Plan a trade (gb-exit + gb-budget + gb-timemachine)": "plan",
    "Risk check, record verdicts (gb-risk)": "risk",
    "Trade odds and history (gb-timemachine)": "time_machine",
    "News and blackouts (gb-news)": "news",
    "Entry window and countdown (gb-entry)": "entry_timer",
    "Budget and limits (gb-budget)": "budget",
    "Manage open trades (gb-exit)": "exit_planner",
    "Review my trading (gb-analyst)": "analyst",
    "Other traders and COT (gb-traders)": "traders",
}


class ToolsModule(Module):
    key = "tools"
    title = "Tools"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.output = "Pick a tool and press Run. For 'Plan a trade', pick the symbol too."
        self.ran_at = 0.0
        self.symbols: list[str] = []

    def update(self, ctx):
        snap = ctx.snapshot
        ready = [r.symbol for r in ctx.outputs.get("scanner", {}).get("ready", [])]
        self.symbols = ready + sorted(r.symbol for r in snap.rows if r.symbol not in ready) if snap else []
        stamp = time.strftime("%H:%M:%S", time.localtime(self.ran_at)) if self.ran_at else ""
        return self.panel("ok", "One-click access to every skill's tool", [
            form("run", [{"name": "tool", "label": "Tool", "type": "select", "options": list(TOOLS)},
                         {"name": "symbol", "label": "Symbol (for Plan)", "type": "select", "options": self.symbols}], "Run"),
            {"kind": "pre", "text": self.output, "label": f"Result {stamp}"},
            kv([["In Claude Code", "/gb-scanner  /gb-news  /gb-entry  /gb-exit  /gb-timemachine  /gb-budget"],
                ["", "/gb-risk  /gb-broker  /gb-alerts  /gb-analyst  /gb-traders"],
                ["Terminal", "python -m gbsystem.cli <tool> [SYMBOL]"]]),
        ])

    def handle(self, ctx, action, payload):
        if action != "run":
            return super().handle(ctx, action, payload)
        from ..cli import plan_text, record_verdicts, render_panel
        tool = TOOLS.get(payload.get("tool", ""))
        if tool is None:
            return {"ok": False, "message": "Pick a tool"}
        if tool == "plan":
            _, self.output = plan_text(ctx, payload.get("symbol", ""))
        else:
            panels = ctx.outputs.get("_panels", {})
            if tool == "risk":
                record_verdicts(ctx.outputs.get("risk", {}).get("tickets", []), ctx.root)
            self.output = render_panel(panels[tool]) if tool in panels else f"{tool} is switched off in settings"
        self.ran_at = time.time()
        return {"ok": True, "message": "Done"}
