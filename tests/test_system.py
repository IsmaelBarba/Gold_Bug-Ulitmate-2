import json
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

from gbsystem.adapters.mt5_files import MT5FilesAdapter
from gbsystem.contract import Account, Position, Snapshot, SymbolSpec, split_symbol
from gbsystem.engine import Engine, load_config
from gbsystem.modules.analyst import build_trades, stats
from gbsystem.modules.entry_timer import window_state
from gbsystem.modules.exit_planner import plan_position
from gbsystem.modules.risk import money_per_unit, size_lots
from gbsystem.modules.time_machine import score_setups

ROOT = Path(__file__).resolve().parent.parent
TIMES = {"week_open_chicago": "19:00", "friday_close_ny": "08:00", "pause_start_chicago": "14:00", "pause_end_chicago": "19:00"}


def snap_dict(state=3, side=1, entry=1.1000, stop=1.0950, target=1.1100, bid=1.1000):
    return {"schema": "gb.snapshot/1", "profile": "t", "server_time": 0, "rows": [{
        "symbol": "EURUSD", "digits": 5, "bid": bid, "ask": bid + 0.0001,
        "setup": {"state": state, "side": side, "event": 1, "entry": entry, "stop": stop, "target": target},
        "locks": {"directions": [1, 1, 1, 1, 1, 1]}, "matrix": {"pct": [99, 99, 99, None, None], "color_code": 1}}]}


class ContractTests(unittest.TestCase):
    def test_parse_snapshot(self):
        s = Snapshot.from_dict(snap_dict())
        r = s.row("EURUSD")
        self.assertEqual(r.setup.label, "Ready")
        self.assertAlmostEqual(r.setup.risk_distance, 0.005)
        self.assertAlmostEqual(r.spread, 0.0001)

    def test_rejects_unknown_schema(self):
        with self.assertRaises(ValueError):
            Snapshot.from_dict({"schema": "other"})

    def test_split_symbol(self):
        self.assertEqual(split_symbol("EURUSD.a"), ("EUR", "USD"))
        self.assertEqual(split_symbol("XAUUSD"), ("XAU", "USD"))
        self.assertEqual(split_symbol("NAS100"), ("NAS100", ""))


class RiskTests(unittest.TestCase):
    def test_size_one_percent_eurusd(self):
        spec = SymbolSpec(digits=5, tick_value=1.0, tick_size=0.00001, vol_min=0.01, vol_step=0.01, vol_max=50)
        per_unit = money_per_unit(spec, "EURUSD", {})
        self.assertAlmostEqual(per_unit, 100000)
        # $100 risk, 50-pip stop -> 0.20 lots
        self.assertAlmostEqual(size_lots(100, 0.0050, per_unit, spec), 0.20)

    def test_too_wide_stop_gives_zero(self):
        spec = SymbolSpec(digits=5, tick_value=1.0, tick_size=0.00001, vol_min=0.01, vol_step=0.01)
        self.assertEqual(size_lots(5, 0.0500, 100000, spec), 0.0)


class ExitTests(unittest.TestCase):
    def pos(self, price, sl=1.0950):
        return Position(ticket=1, symbol="EURUSD", side=1, volume=0.1, open_price=1.1000, price=price, sl=sl, tp=0, profit=0, open_time=0)

    def spec(self):
        return SymbolSpec(digits=5, point=0.00001, candles=[[0, 1.1080, 1.1110, 1.1070, 1.1100]])

    def test_stages(self):
        cfg = {"breakeven_r": 1, "trail_start_r": 2, "trail_bars": 1, "trail_buffer_points": 20, "breakeven_lock_points": 10}
        self.assertEqual(plan_position(self.pos(1.1020), 1.0950, self.spec(), cfg)["stage"], "Initial stop")
        be = plan_position(self.pos(1.1055), 1.0950, self.spec(), cfg)
        self.assertEqual(be["stage"], "Breakeven")
        self.assertAlmostEqual(be["new_sl"], 1.1001)
        tr = plan_position(self.pos(1.1105, sl=1.1001), 1.0950, self.spec(), cfg)
        self.assertEqual(tr["stage"], "Trailing")
        self.assertAlmostEqual(tr["new_sl"], 1.1068)

    def test_never_loosens_stop(self):
        cfg = {"breakeven_r": 1, "trail_start_r": 2, "trail_bars": 1, "trail_buffer_points": 20}
        self.assertIsNone(plan_position(self.pos(1.1105, sl=1.1075), 1.0950, self.spec(), cfg)["new_sl"])


class TimerTests(unittest.TestCase):
    def test_window(self):
        # Monday 2026-12-07 14:52 UTC = 08:52 Chicago -> before the 19:00 week open
        self.assertFalse(window_state(datetime(2026, 12, 7, 14, 52, tzinfo=timezone.utc), TIMES)[0])
        # Tuesday 03:00 UTC = Monday 21:00 Chicago -> open
        self.assertTrue(window_state(datetime(2026, 12, 8, 3, 0, tzinfo=timezone.utc), TIMES)[0])
        # Tuesday 21:00 UTC = 15:00 Chicago -> daily pause
        open_, reason, _ = window_state(datetime(2026, 12, 8, 21, 0, tzinfo=timezone.utc), TIMES)
        self.assertFalse(open_)
        self.assertIn("pause", reason)
        # Friday 14:00 UTC = 09:00 New York -> closed for the week
        self.assertFalse(window_state(datetime(2026, 12, 11, 14, 0, tzinfo=timezone.utc), TIMES)[0])


class JournalTests(unittest.TestCase):
    def test_build_trades_and_stats(self):
        deals = [
            {"position": 1, "symbol": "EURUSD", "type": 0, "entry": 0, "volume": 0.1, "price": 1.1, "profit": 0, "time": 10},
            {"position": 1, "symbol": "EURUSD", "type": 1, "entry": 1, "volume": 0.1, "price": 1.11, "profit": 100, "time": 20},
            {"position": 2, "symbol": "GBPUSD", "type": 1, "entry": 0, "volume": 0.1, "price": 1.3, "profit": 0, "time": 30},
            {"position": 2, "symbol": "GBPUSD", "type": 0, "entry": 1, "volume": 0.1, "price": 1.305, "profit": -50, "time": 40},
        ]
        trades = build_trades(deals)
        self.assertEqual([t["side"] for t in trades], [1, -1])
        st = stats(trades)
        self.assertEqual(st["profit_factor"], 2.0)
        self.assertEqual(st["current_streak"], 1)


class TimeMachineTests(unittest.TestCase):
    def test_scores_target_and_stop(self):
        recs = [{"t": 0, "snapshot": snap_dict(bid=1.1000)},
                {"t": 60, "snapshot": snap_dict(state=1, bid=1.1050)},
                {"t": 120, "snapshot": snap_dict(state=1, bid=1.1101)}]
        res = score_setups(recs, 3600)
        self.assertEqual(res[0]["outcome"], "target")
        self.assertEqual(res[0]["r"], 2.0)
        recs[2]["snapshot"] = snap_dict(state=1, bid=1.0949)
        self.assertEqual(score_setups(recs, 3600)[0]["outcome"], "stop")


class AdapterTests(unittest.TestCase):
    def test_mt5_files_roundtrip(self):
        with tempfile.TemporaryDirectory() as d:
            a = MT5FilesAdapter({"common_files_dir": d}, ROOT)
            snap, acct, problems = a.read()
            self.assertIsNone(snap)
            self.assertTrue(problems)
            g = Path(d) / "gbsys"
            g.mkdir()
            (g / "snapshot.json").write_text(json.dumps(snap_dict()))
            (g / "account.json").write_text(json.dumps({"schema": "gb.account/1", "account": {"balance": 1000, "equity": 1000},
                                                       "positions": [], "symbols": {}, "deals": []}))
            snap, acct, problems = a.read()
            self.assertEqual(snap.rows[0].symbol, "EURUSD")
            self.assertEqual(acct.balance, 1000)
            cid = a.send_command({"action": "BUY", "symbol": "EURUSD", "volume": 0.1, "sl": 1.095})
            text = (g / "cmd" / f"{cid}.cmd").read_text()
            self.assertIn("action=BUY", text)
            self.assertIn("created_gmt=", text)
            (g / "results").mkdir()
            (g / "results" / f"{cid}.res").write_text(f"id={cid}\nok=1\nticket=7\nmessage=done\n")
            self.assertEqual(a.poll_results()[0]["ok"], True)
            self.assertEqual(a.poll_results(), [])


class EngineTests(unittest.TestCase):
    def test_demo_cycle_and_order_flow(self):
        with tempfile.TemporaryDirectory() as d:
            cfg = load_config(ROOT)
            cfg["source"]["adapter"] = "demo"
            cfg["modules"]["news"]["feeds"] = []
            cfg["modules"]["risk"]["require_trading_window"] = False
            for m in ("analyst", "alerts", "time_machine"):
                cfg["modules"][m] = dict(cfg["modules"][m])
            e = Engine(Path(d), cfg)
            tickets = []
            for _ in range(80):
                st = e.cycle()
                tickets = [t for t in e.ctx.outputs["risk"]["tickets"] if t["approved"]]
                if tickets:
                    break
            self.assertEqual(set(st["panels"]), {m.key for m in e.modules})
            for p in st["panels"].values():
                self.assertNotIn("Module error", p["summary"])
            self.assertTrue(tickets, "demo should produce an approved ticket")
            res = e.action("execution", "send_ticket", {"id": tickets[0]["id"]})
            self.assertTrue(res["ok"], res)
            e.cycle()
            self.assertEqual(len(e.ctx.account.positions), 1)
            self.assertFalse(e.action("execution", "send", {"action": "BUY"})["ok"])
            self.assertTrue(e.action("alerts", "add", {"symbol": "EURUSD", "op": "above", "price": "0.5"})["ok"])
            e.cycle()
            self.assertTrue(any("EURUSD above" in a["text"] for a in e.alert_history))


if __name__ == "__main__":
    unittest.main()


class ReplayOddsTests(unittest.TestCase):
    def test_simulate_is_repeatable_and_sane(self):
        import random as _r
        from gbsystem.modules.replay_odds import build_pool, simulate
        rng, bars, c = _r.Random(1), [], 1.1
        for i in range(3000):
            o = c
            c = o * (1 + rng.gauss(0, 0.001))
            bars.append([i * 900, o, max(o, c) * 1.0003, min(o, c) * 0.9997, c])
        pool = build_pool(bars, 900)
        a = simulate(pool, 1.1, 1.095, 1.11, 1, 0, 900, 288, replays=500, seed=19)
        b = simulate(pool, 1.1, 1.095, 1.11, 1, 0, 900, 288, replays=500, seed=19)
        self.assertEqual(a, b)
        self.assertAlmostEqual(a["p_target"] + a["p_stop"] + a["p_neither"], 1.0)
        self.assertEqual(a["r_at_target"], 2.0)
        self.assertTrue(a["verdict"])
        self.assertIsNone(simulate(pool, 1.1, 1.105, 1.11, 1, 0, 900, 288))  # stop above a buy


class AssetClassTests(unittest.TestCase):
    def test_classes(self):
        from gbsystem.contract import asset_class, exposure_currencies
        cases = {"EURUSD.a": "fx", "XAUUSD": "metals", "BTCUSD": "crypto", "ETHUSDT": "crypto",
                 "NAS100": "indices", "US500.cash": "indices", "US30": "indices", "USTEC": "indices", "SPX500": "indices"}
        for sym, cls in cases.items():
            self.assertEqual(asset_class(sym), cls, sym)
        self.assertIn("USD", exposure_currencies("US30"))
        self.assertEqual(exposure_currencies("BTCUSD"), ["BTC", "USD"])

    def test_crypto_window_always_open(self):
        open_, reason, _ = window_state(datetime(2026, 12, 12, 12, 0, tzinfo=timezone.utc), {"mode": "always"})
        self.assertTrue(open_)


class CliTests(unittest.TestCase):
    def test_risk_record_then_send_needs_confirm_and_pass(self):
        import contextlib
        import io
        from gbsystem import cli
        with tempfile.TemporaryDirectory() as d:
            cfg = load_config(ROOT)
            cfg["source"]["adapter"] = "demo"
            cfg["modules"]["news"]["feeds"] = []
            cfg["modules"]["risk"]["require_trading_window"] = False
            e = Engine(Path(d), cfg)
            ticket = None
            for _ in range(80):
                e.cycle()
                ticket = next((t for t in e.ctx.outputs["risk"]["tickets"] if t["approved"]), None)
                if ticket:
                    break
            self.assertIsNotNone(ticket)
            old_root, old_make = cli.ROOT, cli.make_engine
            cli.ROOT, cli.make_engine = Path(d), (lambda args: (e.cycle(), e)[1])
            try:
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    self.assertEqual(cli.main(["send", ticket["symbol"]]), 2)          # no --confirm
                    self.assertEqual(cli.main(["send", ticket["symbol"], "--confirm", "yes"]), 2)  # no PASS yet
                    self.assertEqual(cli.main(["risk", "--record"]), 0)
                    self.assertEqual(cli.main(["send", ticket["symbol"], "--confirm", "yes send it"]), 0)
                self.assertIn("FILLED", out.getvalue())
                self.assertEqual(len(e.adapter.positions), 1)
                log = (Path(d) / "data" / "skills" / "orders_log.jsonl").read_text()
                self.assertIn("yes send it", log)
            finally:
                cli.ROOT, cli.make_engine = old_root, old_make


class IndicatorOptionsTests(unittest.TestCase):
    def test_options_panel(self):
        from gbsystem.modules.base import Context
        from gbsystem.modules.indicator_options import IndicatorOptionsModule
        d = snap_dict(state=4)
        d["rows"][0]["setup"]["brief"] = "Trending H4"
        d["rows"][0]["matrix"]["quality"] = 1.2
        d["version"] = "2.51"
        d["currency_breakouts"] = {"EUR": 3, "USD": -2}
        d["options"] = {"preset": "v2.40 gates", "items": [
            {"id": 0, "name": "Quality >=0.98", "on": True, "count": 0},
            {"id": 2, "name": "H4 ranging", "on": True, "count": 1},
            {"id": 6, "name": "Map display", "on": False, "count": -1}]}
        ctx = Context(root=ROOT, config={}, adapter=None, snapshot=Snapshot.from_dict(d))
        p = IndicatorOptionsModule({}, ROOT).update(ctx)
        self.assertIn("2 of 3 on", p["summary"])
        self.assertEqual(p["blocks"][1]["rows"][0]["cells"][2], "H4 ranging")
        self.assertEqual(p["blocks"][0]["rows"][1]["cells"][2], "blocking 1")

    def test_old_indicator(self):
        from gbsystem.modules.base import Context
        from gbsystem.modules.indicator_options import IndicatorOptionsModule
        ctx = Context(root=ROOT, config={}, adapter=None, snapshot=Snapshot.from_dict(snap_dict()))
        self.assertEqual(IndicatorOptionsModule({}, ROOT).update(ctx)["status"], "warn")


class CurrencyMeterTests(unittest.TestCase):
    def test_meter_panel(self):
        from gbsystem.modules.base import Context
        from gbsystem.modules.currency_meter import CurrencyMeterModule
        d = snap_dict()
        d["bstrength"] = {"frames": ["M15", "H1", "H4"], "top_n": 1, "pairs_found": 28,
                          "currencies": {"EUR": {"combined": 40, "move": 1, "rank": 1, "frames": [50, 30, None]},
                                         "USD": {"combined": -40, "move": -1, "rank": 2, "frames": [-50, -30, -20]}},
                          "best": [{"pair": "EURUSD", "side": 1, "spread": 80}]}
        p = CurrencyMeterModule({}, ROOT).update(Context(root=ROOT, config={}, adapter=None, snapshot=Snapshot.from_dict(d)))
        self.assertIn("strongest EUR, weakest USD", p["summary"])
        self.assertEqual(p["blocks"][0]["rows"][0]["cells"], ["1", "EUR", "+40 ▲", "+50", "+30", "n/a"])
        self.assertEqual(p["blocks"][0]["rows"][1]["tone"], "sell")
