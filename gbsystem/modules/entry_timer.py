"""Entry timer: the next M15 decision, and whether the trading window is open.

Mirrors the indicator's own rules: decide at each M15 close (+ delay), trade from
Monday 19:00 Chicago to Friday 08:00 New York, daily pause 14:00-19:00 Chicago.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from .base import Module, kv

try:
    from zoneinfo import ZoneInfo
except ImportError:  # pragma: no cover
    ZoneInfo = None


def _hm(text: str) -> tuple[int, int]:
    h, m = text.split(":")
    return int(h), int(m)


def _zone(name: str):
    try:
        return ZoneInfo(name)
    except Exception:  # tzdata missing on Windows: pip install tzdata
        return None


def window_state(now_utc: datetime, cfg: dict) -> tuple[bool, str, datetime]:
    """Return (open, reason, next_change_utc). cfg mode "always" = 24/7 (crypto)."""
    if cfg.get("mode") == "always":
        return True, "Open 24/7", now_utc + timedelta(days=7)
    chi, ny = _zone("America/Chicago"), _zone("America/New_York")
    if chi is None or ny is None:
        return True, "Time zones unavailable (pip install tzdata); window not checked", now_utc + timedelta(hours=1)

    def is_open(t: datetime) -> tuple[bool, str]:
        c, n = t.astimezone(chi), t.astimezone(ny)
        wo, fc = _hm(cfg.get("week_open_chicago", "19:00")), _hm(cfg.get("friday_close_ny", "08:00"))
        ps, pe = _hm(cfg.get("pause_start_chicago", "14:00")), _hm(cfg.get("pause_end_chicago", "19:00"))
        wd = c.weekday()  # Mon=0
        if wd == 5 or wd == 6:
            return False, "Weekend"
        if wd == 0 and (c.hour, c.minute) < wo:
            return False, f"Week opens Monday {wo[0]:02d}:{wo[1]:02d} Chicago"
        if n.weekday() == 4 and (n.hour, n.minute) >= fc:
            return False, "Friday close (before the New York open)"
        if ps != pe and ps <= (c.hour, c.minute) < pe:
            return False, f"Daily pause until {pe[0]:02d}:{pe[1]:02d} Chicago"
        return True, "Trading window open"

    state, reason = is_open(now_utc)
    t = now_utc.replace(second=0, microsecond=0)
    for _ in range(7 * 24 * 4):  # 15-minute steps, one week
        t += timedelta(minutes=15)
        if is_open(t)[0] != state:
            break
    return state, reason, t


class EntryTimerModule(Module):
    key = "entry_timer"
    title = "Entry timer"

    def update(self, ctx):
        now = datetime.fromtimestamp(ctx.now, timezone.utc)
        step = int(self.cfg.get("decision_tf_min", 15)) * 60
        delay = int(self.cfg.get("close_delay_sec", 10))
        if ctx.snapshot and ctx.snapshot.settings.get("m15_close_delay_sec") is not None:
            delay = int(ctx.snapshot.settings["m15_close_delay_sec"])
        epoch = int(ctx.now)
        next_close = epoch - epoch % step + step
        remaining = next_close + delay - epoch
        open_, reason, change = window_state(now, self.cfg)
        # Per asset class: fx / metals / indices / crypto can each override the default window.
        by_class = {"fx": (open_, reason), "metals": (open_, reason), "other": (open_, reason)}
        rows_cls = []
        for cls, override in (self.cfg.get("asset_classes") or {}).items():
            merged = dict(self.cfg, **override)
            o, rsn, ch = window_state(now, merged)
            by_class[cls] = (o, rsn)
            rows_cls.append([cls.capitalize(), ("Open" if o else "Closed") + f" ({rsn})", "ok" if o else "warn"])
        for cls in ("indices", "crypto"):
            by_class.setdefault(cls, (open_, reason))
        disp = _zone(ctx.config.get("timezone", {}).get("display", "America/Chicago")) or timezone.utc
        ctx.outputs[self.key] = {"window_open": open_, "reason": reason, "next_decision": next_close + delay, "by_class": by_class}
        mins, secs = divmod(remaining, 60)
        return self.panel("ok" if open_ else "warn", f"{reason}. Next decision in {mins}:{secs:02d}", [
            {"kind": "countdown", "target": next_close + delay, "label": "Next M15 decision"},
            kv([["Window", "Open" if open_ else "Closed", "ok" if open_ else "warn"],
                ["Why", reason],
                ["Changes at", change.astimezone(disp).strftime("%a %H:%M %Z")],
                ["Now", now.astimezone(disp).strftime("%a %H:%M:%S %Z")]] + rows_cls),
        ])
