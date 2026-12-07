"""Order execution: sends risk-approved tickets and stop moves to GB_Bridge.

mode "off"     : nothing is sent
mode "confirm" : each ticket gets a Send button (default)
mode "auto"    : approved tickets and planned stop moves go out by themselves
The EA has its own kill switch (InpAllowTrading) and lot cap on top of this.
"""
from __future__ import annotations

import time

from ..contract import side_name
from .base import Module, items, kv, table


class ExecutionModule(Module):
    key = "execution"
    title = "Order execution"

    def __init__(self, cfg, root):
        super().__init__(cfg, root)
        self.sent: dict[str, dict] = {}     # command id -> record
        self.done_tickets: set[str] = set()  # risk ticket ids already sent
        self.log: list[dict] = []
        self.tickets: dict[str, dict] = {}

    def _can_send(self, ctx) -> tuple[bool, str]:
        if self.cfg.get("mode", "confirm") == "off":
            return False, "Execution mode is off"
        if not getattr(ctx.adapter, "can_trade", False):
            return False, f"The {ctx.adapter.name} source cannot trade"
        if ctx.account is None or not ctx.account.trading_allowed:
            return False, "GB_Bridge reports trading off (InpAllowTrading / Algo Trading)"
        return True, ""

    def _send(self, ctx, command: dict, label: str) -> dict:
        ok, why = self._can_send(ctx)
        if not ok:
            return {"ok": False, "message": why}
        cid = ctx.adapter.send_command(command)
        self.sent[cid] = {"label": label, "time": time.time(), "status": "sent"}
        self.log.insert(0, {"text": f"Sent {label}", "tone": "info", "time": time.time()})
        return {"ok": True, "message": f"Sent {label}"}

    def ticket_command(self, t: dict) -> dict:
        return {"action": "BUY" if t["side"] == 1 else "SELL", "symbol": t["symbol"], "volume": t["volume"],
                "sl": t["sl"], "tp": t.get("tp") or 0, "comment": f"{self.cfg.get('comment_prefix', 'GB2')} {t.get('trigger', '')}"[:31]}

    def update(self, ctx):
        for res in ctx.adapter.poll_results():
            rec = self.sent.get(res.get("id", ""), {"label": res.get("id", "?")})
            rec["status"] = "filled" if res.get("ok") else "rejected"
            text = f"{rec['label']}: {res.get('message', '')}"
            self.log.insert(0, {"text": text, "tone": "ok" if res.get("ok") else "sell", "time": time.time()})
            ctx.notify(text, "info" if res.get("ok") else "warn", self.key, f"res:{res.get('id')}")
        del self.log[50:]
        tickets = ctx.outputs.get("risk", {}).get("tickets", [])
        self.tickets = {t["id"]: t for t in tickets}
        mode = self.cfg.get("mode", "confirm")
        can, why = self._can_send(ctx)
        if mode == "auto" and can:
            for t in tickets:
                if t["approved"] and t["id"] not in self.done_tickets:
                    self.done_tickets.add(t["id"])
                    self._send(ctx, self.ticket_command(t), f"{side_name(t['side'])} {t['volume']} {t['symbol']} (auto)")
        ex = ctx.outputs.get("exit_planner", {})
        if can and (mode == "auto" or ex.get("auto")):
            for m in ex.get("modifies", []):
                k = f"mod:{m['ticket']}:{m['sl']}"
                if k not in self.done_tickets:
                    self.done_tickets.add(k)
                    self._send(ctx, m, f"stop {m['symbol']} #{m['ticket']} -> {m['sl']} (auto)")
        rows = []
        for t in tickets:
            sent = t["id"] in self.done_tickets
            actions = [] if sent or not t["approved"] else [{"label": "Send order", "module": self.key, "action": "send_ticket",
                                                              "payload": {"id": t["id"]}, "confirm": f"Send {side_name(t['side'])} {t['volume']} {t['symbol']}?"}]
            rows.append({"cells": [t["symbol"], side_name(t["side"]), f"{t['volume']:.2f}", t["sl"],
                                   "sent" if sent else ("ready" if t["approved"] else "blocked")],
                         "tone": "muted" if sent or not t["approved"] else ("buy" if t["side"] == 1 else "sell"), "actions": actions})
        if ctx.account:
            for p in ctx.account.positions:
                rows.append({"cells": [p.symbol, side_name(p.side), f"{p.volume:.2f}", p.sl or "none", f"open #{p.ticket}"],
                             "tone": "", "actions": [{"label": "Close", "module": self.key, "action": "send",
                                                      "payload": {"action": "CLOSE", "ticket": p.ticket, "symbol": p.symbol},
                                                      "confirm": f"Close {p.symbol} #{p.ticket}?"}]})
        return self.panel("ok" if can else "warn", f"Mode: {mode}" + ("" if can else f" | {why}"), [
            kv([["Mode", mode], ["Can send", "yes" if can else why, "ok" if can else "warn"]]),
            table(["Symbol", "Side", "Lots", "Stop", "State"], rows, "No tickets or positions"),
            items(self.log[:10], "No orders sent yet"),
        ])

    def handle(self, ctx, action, payload):
        if action == "send_ticket":
            t = self.tickets.get(payload.get("id", ""))
            if not t:
                return {"ok": False, "message": "That ticket is gone (setup changed)"}
            if not t["approved"]:
                return {"ok": False, "message": "Risk manager blocked it: " + "; ".join(t["checks"])}
            if t["id"] in self.done_tickets:
                return {"ok": False, "message": "Already sent"}
            res = self._send(ctx, self.ticket_command(t), f"{side_name(t['side'])} {t['volume']} {t['symbol']}")
            if res["ok"]:
                self.done_tickets.add(t["id"])
            return res
        if action == "send":
            if payload.get("action") not in ("MODIFY", "CLOSE"):
                return {"ok": False, "message": "Only stop moves and closes can be sent directly"}
            label = f"{payload['action'].lower()} {payload.get('symbol', '')} #{payload.get('ticket')}"
            return self._send(ctx, payload, label)
        return super().handle(ctx, action, payload)
