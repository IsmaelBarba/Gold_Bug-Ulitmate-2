"""Command line for the gb-* Claude skills (and for you).

    python -m gbsystem.cli scanner            # one module's panel as text
    python -m gbsystem.cli all                # every panel
    python -m gbsystem.cli plan EURUSD        # entry / stop / target / size / checks / odds
    python -m gbsystem.cli risk --record      # PASS / BLOCK per ticket, saved for gb-broker
    python -m gbsystem.cli send EURUSD --confirm "yes, buy it"   # needs a PASS from today
    python -m gbsystem.cli move-stop 12345 1.0850 --confirm "yes"
    python -m gbsystem.cli close 12345 --confirm "yes"
    python -m gbsystem.cli alert add EURUSD above 1.0900 "break of the range"
    python -m gbsystem.cli alert list | alert delete <id>
Add --json for machine-readable output and --source demo|mt5_files|replay to pick
the data source (default: config/settings.json).
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

from .engine import Engine, load_config
from .modules.base import load_json, save_json

ROOT = Path(__file__).resolve().parent.parent


def render_panel(p: dict) -> str:
    out = [f"== {p['title']} [{p['status']}] {p['summary']}"]
    for b in p.get("blocks", []):
        kind = b.get("kind")
        if kind == "kv":
            out += [f"  {item[0]}: {item[1]}" for item in b["items"]]
        elif kind == "list":
            out += [f"  - {i['text']}" for i in b["items"]] or ([f"  ({b['empty']})"] if b.get("empty") else [])
        elif kind == "table":
            if not b["rows"]:
                out.append(f"  ({b['empty']})")
                continue
            cols = b["columns"]
            rows = [[str(c) for c in r["cells"]] for r in b["rows"]]
            widths = [min(48, max(len(cols[i]), *(len(r[i]) for r in rows if i < len(r)))) for i in range(len(cols))]
            out.append("  " + "  ".join(c.ljust(w) for c, w in zip(cols, widths)))
            out += ["  " + "  ".join(c[:w].ljust(w) for c, w in zip(r, widths)) for r in rows]
        elif kind == "countdown":
            s = max(0, int(b["target"] - time.time()))
            out.append(f"  {b['label']}: {s // 60}:{s % 60:02d}")
    return "\n".join(out)


def make_engine(args) -> Engine:
    cfg = load_config(ROOT)
    if args.source:
        cfg.setdefault("source", {})["adapter"] = args.source
    cfg["modules"]["time_machine"]["record"] = False  # only the dashboard records
    engine = Engine(ROOT, cfg)
    engine.cycle()
    if cfg["source"].get("adapter") == "mt5_files":
        time.sleep(0.2)
    engine.cycle()  # second pass: bars requested on the first pass may have arrived
    return engine


def verdict_path(root: Path | None = None) -> Path:
    return (root or ROOT) / "data" / "skills" / "risk_verdicts.json"


def record_verdicts(tickets: list[dict], root: Path | None = None) -> None:
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    data = load_json(verdict_path(root), {})
    data = {k: v for k, v in data.items() if v.get("day") == today}
    for t in tickets:
        data[t["id"]] = {"day": today, "pass": t["approved"], "checks": t["checks"], "symbol": t["symbol"],
                         "side": t["side"], "volume": t["volume"], "sl": t["sl"], "time": time.time()}
    save_json(verdict_path(root), data)


def log_order(entry: dict) -> None:
    p = ROOT / "data" / "skills" / "orders_log.jsonl"
    p.parent.mkdir(parents=True, exist_ok=True)
    with p.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(dict(entry, time=time.time())) + "\n")


def wait_result(engine: Engine, cid_hint: str, timeout: float = 15) -> str:
    end = time.time() + timeout
    while time.time() < end:
        for res in engine.adapter.poll_results():
            return f"{'FILLED' if res.get('ok') else 'REJECTED'}: {res.get('message', '')} (ticket {res.get('ticket', '-')})"
        time.sleep(0.5)
    return "Sent. No answer from GB_Bridge yet; check the dashboard's Order execution panel."


def find_ticket(engine: Engine, symbol: str) -> dict | None:
    sym = symbol.upper()
    return next((t for t in engine.ctx.outputs.get("risk", {}).get("tickets", []) if t["symbol"].upper() == sym), None)


def plan_text(ctx, symbol: str) -> tuple[dict, str]:
    """Entry, stop, target, size, risk verdict and Monte Carlo odds for one symbol."""
    sym = symbol.upper()
    t = next((x for x in ctx.outputs.get("risk", {}).get("tickets", []) if x["symbol"].upper() == sym), None)
    if not t:
        row = ctx.snapshot.row(sym) if ctx.snapshot else None
        why = f"{row.symbol} is {row.setup.label}: {row.setup.reason}" if row else "symbol not on the scanner"
        return {"ticket": None, "why": why}, f"No Ready setup for {sym}. {why}"
    odds = ctx.outputs.get("time_machine", {}).get("odds", {}).get(t["id"])
    side = "BUY" if t["side"] == 1 else "SELL"
    risk = abs(t["entry"] - t["sl"])
    r_target = abs(t["target"] - t["entry"]) / risk if risk and t.get("target") else None
    lines = [f"{t['symbol']} {side} | {t['trigger']}",
             f"  entry {t['entry']}  stop {t['sl']}  trail-start {t['target']} ({r_target:.2f}R)" if r_target else f"  entry {t['entry']}  stop {t['sl']}",
             f"  size {t['volume']:.2f} lots, risk {t['risk_money']:,.2f} {ctx.account.currency if ctx.account else ''}",
             f"  risk check: {'PASS' if t['approved'] else 'BLOCK: ' + '; '.join(t['checks'])}"]
    if odds:
        lines.append(f"  odds ({odds['replays']} replays, seed {odds['seed']}): target first {odds['p_target']:.1%}, "
                     f"stop first {odds['p_stop']:.1%}, neither {odds['p_neither']:.1%}, avg R {odds['avg_R']:+.3f}")
        lines.append(f"  {odds['verdict']}")
    else:
        lines.append("  odds: not ready yet (waiting for bars from GB_Bridge)")
    return dict(t, odds=odds), "\n".join(lines)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="gbsystem.cli", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command")
    ap.add_argument("args", nargs="*")
    ap.add_argument("--source", choices=["mt5_files", "demo", "replay"])
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--record", action="store_true", help="risk: save verdicts for gb-broker")
    ap.add_argument("--confirm", default="", help="send/close/move-stop: the user's own words approving this one order")
    a = ap.parse_args(argv)
    engine = make_engine(a)
    st, ctx = engine.state, engine.ctx

    def emit(obj, text: str):
        print(json.dumps(obj, indent=1, default=str) if a.json else text)

    for p in st["problems"]:
        print(f"note: {p}", file=sys.stderr)

    cmd = a.command.replace("-", "_")
    if cmd == "all":
        emit(st["panels"], "\n\n".join(render_panel(st["panels"][k]) for k, _ in st["layout"] if k in st["panels"]))
        return 0
    if cmd in st["panels"]:
        if cmd == "risk" and a.record:
            record_verdicts(ctx.outputs["risk"]["tickets"])
        emit(st["panels"][cmd], render_panel(st["panels"][cmd]))
        return 0

    if cmd == "plan":
        if not a.args:
            print("usage: plan SYMBOL")
            return 2
        obj, text = plan_text(ctx, a.args[0])
        emit(obj, text)
        return 0 if obj.get("ticket", True) is not None else 1

    if cmd in ("send", "close", "move_stop"):
        if not a.confirm.strip():
            print("Refused: pass --confirm with the user's own words approving this one order.")
            return 2
        execm = next(m for m in engine.modules if m.key == "execution")
        ok, why = execm._can_send(ctx)
        if not ok:
            print(f"Refused: {why}")
            return 2
        if cmd == "send":
            t = find_ticket(engine, a.args[0]) if a.args else None
            if not t:
                print("Refused: no current Ready setup for that symbol.")
                return 2
            v = load_json(verdict_path(), {}).get(t["id"])
            today = datetime.now(timezone.utc).strftime("%Y-%m-%d")
            if not v or v.get("day") != today or not v.get("pass"):
                print("Refused: run `risk --record` first; this exact ticket needs a PASS from today.")
                return 2
            if not t["approved"]:
                print("Refused: the risk check now blocks it: " + "; ".join(t["checks"]))
                return 2
            command = execm.ticket_command(t)
        elif cmd == "close":
            command = {"action": "CLOSE", "ticket": int(a.args[0])}
        else:
            command = {"action": "MODIFY", "ticket": int(a.args[0]), "sl": float(a.args[1]), "tp": 0}
            pos = next((p for p in ctx.account.positions if p.ticket == command["ticket"]), None)
            if pos is None:
                print("Refused: no open position with that ticket.")
                return 2
            command["symbol"], command["tp"] = pos.symbol, pos.tp or 0
            if pos.sl and (command["sl"] - pos.sl) * pos.side < 0:
                print("Refused: that would move the stop further away. Stops only tighten.")
                return 2
        cid = engine.adapter.send_command(command)
        log_order({"id": cid, "command": command, "confirm": a.confirm})
        print(f"Sent {command['action']} ({cid}). {wait_result(engine, cid)}")
        return 0

    if cmd == "alert":
        alerts = next(m for m in engine.modules if m.key == "alerts")
        sub = a.args[0] if a.args else "list"
        if sub == "add" and len(a.args) >= 4:
            res = alerts.handle(ctx, "add", {"symbol": a.args[1].upper(), "op": a.args[2], "price": a.args[3],
                                             "note": " ".join(a.args[4:])})
        elif sub == "delete" and len(a.args) >= 2:
            res = alerts.handle(ctx, "delete", {"id": a.args[1]})
        else:
            emit(alerts.alerts, "\n".join(f"{x['id']}  {x['symbol']} {x['op']} {x['price']}  {'fired' if x.get('fired') else 'armed'}  {x.get('note', '')}"
                                          for x in alerts.alerts) or "No price alerts.")
            return 0
        print(res["message"])
        return 0 if res["ok"] else 1

    print(f"Unknown command {a.command!r}. Modules: {', '.join(st['panels'])}; also all, plan, send, close, move-stop, alert.")
    return 2


if __name__ == "__main__":
    sys.exit(main())
