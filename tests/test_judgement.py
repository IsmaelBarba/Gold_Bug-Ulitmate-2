import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from gbsystem.contract import Account, Position, Snapshot
from gbsystem.modules.base import Context
from gbsystem.modules.decision_aid import DecisionAidModule, assess, cost_band, session_of
from gbsystem.modules.judgement import JudgementModule, diff_se, verdict, walk, new_paper

T0 = 1765800000  # 2025-12-15 12:00 UTC, a Monday (07:00 New York)
CFG = {"modules": {"decision_aid": {"commission_bp": {"fx": 0.7}}}, "timezone": {"display": "UTC"}}


def snap(symbol="EURUSD", state=3, side=1, event=1, bid=1.1000, stop=1.0950):
    return Snapshot.from_dict({"schema": "gb.snapshot/1", "rows": [{
        "symbol": symbol, "digits": 5, "bid": bid, "ask": round(bid + 0.0001, 5),
        "setup": {"state": state, "side": side, "event": event, "entry": bid, "stop": stop, "target": bid + 0.01}}]})


ROOT = [Path(tempfile.gettempdir())]


def ctx(now, snapshot, account=None, trades=None):
    c = Context(root=ROOT[0], config=CFG, adapter=SimpleNamespace(name="mt5_files"), snapshot=snapshot, account=account, now=now)
    c.outputs["analyst"] = {"trades": trades or []}
    c.outputs["news"] = {"events": [], "blocked": {}}
    return c


class DecisionAidTests(unittest.TestCase):
    def test_cost_share_of_stop(self):
        r = snap().rows[0]
        a = assess(r, T0, [], {}, None, {"commission_bp": {"fx": 0.7}})
        # spread 0.0001 + commission 0.7bp of 1.10005 = 0.000077 -> 0.000177 / 0.005 stop
        self.assertAlmostEqual(a["cost_pct"], 3.5, places=1)
        self.assertEqual(a["cost_tone"], "ok")
        self.assertEqual(cost_band(12, {})[1], "sell")

    def test_sessions(self):
        self.assertEqual(session_of(T0 + 3600 * 1)[0], "New York open")    # 08:00 NY
        self.assertEqual(session_of(T0 - 3600 * 3)[0], "London open")      # 04:00 NY
        self.assertEqual(session_of(T0 + 3600 * 5)[0], "New York")         # 12:00 NY

    def test_news_ahead_flags(self):
        r = snap().rows[0]
        ev = [{"time": T0 + 3600, "currency": "USD", "title": "CPI", "impact": "High"}]
        a = assess(r, T0, ev, {}, None, {})
        self.assertIn("news", a["flags"])
        self.assertIn("CPI", a["news_text"])
        far = assess(r, T0, [{"time": T0 + 20 * 3600, "currency": "USD", "title": "NFP"}], {}, None, {})
        self.assertNotIn("news", far["flags"])

    def test_news_spike_warning(self):
        r = snap().rows[0]
        ev = [{"time": T0 - 600, "currency": "USD", "title": "Non-Farm Payrolls"}]
        a = assess(r, T0, [], {}, None, {}, ev)
        self.assertIn("chase", a["news_text"])
        self.assertIn("news", a["flags"])
        self.assertNotIn("chase", assess(r, T0 + 3600, [], {}, None, {}, ev)["news_text"])

    def test_panel_never_sends_orders(self):
        m = DecisionAidModule({}, Path("."))
        p = m.update(ctx(T0, snap()))
        acts = [a for row in p["blocks"][0]["rows"] for a in row["actions"]]
        self.assertTrue(acts)
        self.assertTrue(all(a["module"] == "judgement" for a in acts))


class PaperTradeTests(unittest.TestCase):
    def test_walk_target_and_stop(self):
        p = new_paper(1, 1.1000, 1.1001, 0.0051, 0.0, 2.0, T0)
        walk(p, 1.1050, 1.1051, T0 + 60, 3600)
        self.assertEqual(p["outcome"], "open")
        walk(p, 1.1110, 1.1111, T0 + 120, 3600)
        self.assertEqual(p["outcome"], "target")
        self.assertAlmostEqual(p["r"], 2.0)
        q = new_paper(-1, 1.1000, 1.1001, 0.0050, 0.0, 2.0, T0)
        walk(q, 1.1100, 1.1101, T0 + 60, 3600)  # gap far through the stop is capped at -1R
        self.assertEqual((q["outcome"], q["r"]), ("stop", -1.0))

    def test_stats(self):
        d, se = diff_se([1, 1, -1, 1], [-1, -1, 1, -1])
        self.assertAlmostEqual(d, 1.0)
        self.assertEqual(verdict(d, se, 4, 30, "a", "b")[1], "muted")
        self.assertEqual(verdict(0.5, 0.1, 40, 30, "a", "b")[0], "a")


class JournalTests(unittest.TestCase):
    def test_taken_skipped_against_and_own(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ROOT[0] = root
            m = JudgementModule({"plan_hours": 72, "match_window_min": 120}, root)
            acct = Account(server_time=T0 + 7200, gmt_time=T0)
            m.update(ctx(T0 - 10, None, acct))  # journal starts
            # Signal 1 EURUSD BUY: you buy it 10 minutes later (server time is GMT+2)
            m.update(ctx(T0, snap(event=1), acct))
            acct.positions = [Position(ticket=11, symbol="EURUSD", side=1, volume=0.1, open_price=1.1001, price=1.1001,
                                       sl=1.0950, tp=0, profit=0, open_time=T0 + 600 + 7200)]
            m.update(ctx(T0 + 600, snap(event=1), acct))
            s1 = m.data["signals"]["EURUSD|1|1"]
            self.assertEqual(s1["decision"], "taken")
            # Signal 2 GBPUSD SELL: you skip it with a reason
            g = snap("GBPUSD", side=-1, event=2, bid=1.3000, stop=1.3050)
            m.update(ctx(T0 + 700, g, acct))
            res = m.handle(ctx(T0 + 701, g, acct), "intent", {"id": "GBPUSD|-1|2", "decision": "skip", "reason": "news"})
            self.assertTrue(res["ok"])
            # Signal 3 USDJPY BUY: you sell it instead
            j = snap("USDJPY", side=1, event=3, bid=150.00, stop=149.50)
            m.update(ctx(T0 + 800, j, acct))
            acct.positions.append(Position(ticket=12, symbol="USDJPY", side=-1, volume=0.1, open_price=150.0, price=150.0,
                                           sl=150.5, tp=0, profit=0, open_time=T0 + 900 + 7200))
            # An own idea on AUDUSD with no signal
            acct.positions.append(Position(ticket=13, symbol="AUDUSD", side=1, volume=0.1, open_price=0.66, price=0.66,
                                           sl=0.655, tp=0, profit=0, open_time=T0 + 950 + 7200))
            m.update(ctx(T0 + 1000, j, acct))
            self.assertEqual(m.data["signals"]["USDJPY|1|3"]["decision"], "against")
            self.assertIn("13", m.data["own"])
            # Two hours later: GBPUSD is skipped (reason kept), EURUSD trade closed at +1.5R
            trades = [{"position": 11, "symbol": "EURUSD", "side": 1, "open_time": T0 + 600 + 7200, "r": 1.5, "pnl": 75.0}]
            acct.positions = []
            m.update(ctx(T0 + 3 * 3600, g, acct, trades))
            s2 = m.data["signals"]["GBPUSD|-1|2"]
            self.assertEqual((s2["decision"], s2["reason"]), ("skipped", "news"))
            self.assertEqual(m.data["signals"]["EURUSD|1|1"]["trade"]["r"], 1.5)
            # EURUSD reaches the plan target, then the time limit ends the others
            m.update(ctx(T0 + 4 * 3600, snap(event=1, bid=1.1120), acct, trades))
            self.assertEqual(s1["plan"]["outcome"], "target")
            self.assertEqual(s1["mirror"]["outcome"], "stop")
            m.update(ctx(T0 + 80 * 3600, g, acct, trades))
            rep = m.report()
            self.assertEqual(rep["selection"]["n_taken"], 1)
            self.assertEqual(rep["selection"]["n_skipped"], 1)
            self.assertEqual(rep["management"]["n"], 1)
            self.assertIn("news", rep["reasons"])
            m.export(ctx(T0, None))
            text = (root / "data/skills/exports/judgement_journal.csv").read_text()
            self.assertIn("own idea", text)
            self.assertIn("taken", text)

    def test_refire_is_one_signal_and_history_ignored(self):
        with tempfile.TemporaryDirectory() as tmp:
            ROOT[0] = Path(tmp)
            m = JudgementModule({}, Path(tmp))
            acct = Account(server_time=T0, gmt_time=T0)
            old = [{"position": 1, "symbol": "EURUSD", "side": 1, "open_time": T0 - 86400, "r": -1.0, "pnl": -50}]
            m.update(ctx(T0, snap(event=1), acct, old))
            m.update(ctx(T0 + 900, snap(event=2), acct, old))
            self.assertEqual(len(m.data["signals"]), 1)
            self.assertEqual(m.data["own"], {})


if __name__ == "__main__":
    unittest.main()
