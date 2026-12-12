"""The data contract between the indicator and the rest of the system.

If the GoldBug dashboard changes, update `GBExport.mqh` (or write a new
adapter) so it still produces this shape. Nothing else needs to move.
Schema ids: gb.snapshot/1 (indicator) and gb.account/1 (GB_Bridge EA).
"""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Optional

SNAPSHOT_SCHEMA = "gb.snapshot/1"
ACCOUNT_SCHEMA = "gb.account/1"

# GB_SETUP_STATE in the indicator
SETUP_DATA, SETUP_WATCH, SETUP_PREVIEW, SETUP_CONFIRMED, SETUP_BLOCKED = range(5)
SETUP_LABELS = {0: "Data", 1: "Watching", 2: "Preview", 3: "Ready", 4: "Blocked"}
# Higher sorts first on the scanner
SETUP_RANK = {SETUP_CONFIRMED: 4, SETUP_PREVIEW: 3, SETUP_BLOCKED: 2, SETUP_WATCH: 1, SETUP_DATA: 0}

# BO_HIGHLIGHT in the indicator
MATRIX_COLORS = {0: "none", 1: "full_up", -1: "full_down", 2: "pair_up", -2: "pair_down", 9: "conflict"}

# Buffer map of the unmodified indicator (iCustom fallback, chart symbol only)
BUFFERS = {
    "setup_state": 35, "setup_side": 36, "setup_event": 37, "profile": 39,
    "entry": 40, "stop": 41, "target": 42, "color_code": 21,
    "matrix_pct": [25, 26, 27, 28, 29], "lock_dir": [0, 1, 2, 3, 4, 5],
}


def side_name(side: int) -> str:
    return "BUY" if side == 1 else "SELL" if side == -1 else "-"


FX = {"EUR", "USD", "GBP", "JPY", "AUD", "NZD", "CAD", "CHF", "SEK", "NOK", "SGD", "HKD", "MXN", "ZAR", "TRY", "PLN", "CNH"}
METALS = {"XAU", "XAG", "XPT", "XPD"}
CRYPTO = {"BTC", "ETH", "XRP", "SOL", "LTC", "ADA", "DOGE", "BNB", "DOT", "LINK", "BCH", "AVAX", "XBT"}
# Index CFD names vary by broker; each maps to the currency whose news moves it.
INDICES = {
    "NAS100": "USD", "US100": "USD", "USTEC": "USD", "NDX": "USD", "NASDAQ": "USD", "NQ": "USD",
    "US500": "USD", "SPX500": "USD", "SP500": "USD", "SPX": "USD", "US500CASH": "USD", "ES": "USD",
    "US30": "USD", "DJ30": "USD", "DOW": "USD", "WS30": "USD", "DJI": "USD", "YM": "USD",
    "US2000": "USD", "GER40": "EUR", "DE40": "EUR", "UK100": "GBP", "JP225": "JPY", "EU50": "EUR", "AUS200": "AUD",
}


def _core(symbol: str) -> str:
    """EURUSD.a / m.NAS100 / US30.cash -> EURUSD / NAS100 / US30"""
    s = symbol.upper()
    for sep in (".", "_", "#", "-"):
        parts = [p for p in s.split(sep) if p]
        if len(parts) > 1:
            s = max(parts, key=lambda p: (p in INDICES, len(p)))
    return "".join(ch for ch in s if ch.isalnum())


def asset_class(symbol: str) -> str:
    """fx | metals | crypto | indices | other"""
    core = _core(symbol)
    if core in INDICES or any(core.startswith(k) for k in INDICES if len(k) > 3):
        return "indices"
    a = split_symbol(symbol)[0]
    if a in CRYPTO:
        return "crypto"
    if a in METALS:
        return "metals"
    if a in FX:
        return "fx"
    return "other"


def split_symbol(symbol: str) -> tuple[str, str]:
    """EURUSD.a -> (EUR, USD); BTCUSD -> (BTC, USD); NAS100 -> (NAS100, '')."""
    core = "".join(ch for ch in _core(symbol) if ch.isalpha())
    known = FX | METALS
    for start in range(0, max(1, len(core) - 5)):
        a, b = core[start:start + 3], core[start + 3:start + 6]
        if a in known and b in known:
            return a, b
    for c in sorted(CRYPTO, key=len, reverse=True):
        if core.startswith(c):
            rest = core[len(c):]
            quote = "USD" if rest.startswith(("USD", "USDT", "USDC")) else rest[:3]
            return c, quote
    return _core(symbol), ""


def exposure_currencies(symbol: str) -> list[str]:
    """Currencies whose news and exposure limits apply to this symbol."""
    cls = asset_class(symbol)
    if cls == "indices":
        core = _core(symbol)
        key = core if core in INDICES else next(k for k in INDICES if len(k) > 3 and core.startswith(k))
        return [INDICES[key], core]
    base, quote = split_symbol(symbol)
    if cls in ("crypto", "metals"):
        return [base, quote or "USD"]
    return [c for c in (base, quote) if c]


@dataclass
class Setup:
    state: int = 0
    side: int = 0
    label: str = ""
    reason: str = ""
    trigger: str = ""
    brief: str = ""
    event: int = 0
    since: int = 0
    entry: Optional[float] = None
    stop: Optional[float] = None
    target: Optional[float] = None

    @property
    def has_plan(self) -> bool:
        return bool(self.entry and self.stop and self.entry != self.stop)

    @property
    def risk_distance(self) -> float:
        return abs((self.entry or 0) - (self.stop or 0)) if self.has_plan else 0.0


@dataclass
class Row:
    symbol: str
    digits: int = 5
    bid: Optional[float] = None
    ask: Optional[float] = None
    setup: Setup = field(default_factory=Setup)
    lock_directions: list[int] = field(default_factory=list)
    lock_opportunities: list[int] = field(default_factory=list)
    full_opportunity: int = 0
    stage: int = 0
    bias: int = 0
    ready: bool = False
    matrix_pct: Optional[list[Optional[float]]] = None
    color_code: int = 0
    conflict: bool = False
    matrix_side: int = 0               # v2.50: Matrix side now (3 of 4 at +/-99), 0 = none
    quality: Optional[float] = None    # v2.50: breakout quality score of the last evaluated setup
    error: str = ""

    @property
    def spread(self) -> float:
        if self.bid is None or self.ask is None:
            return 0.0
        return max(0.0, self.ask - self.bid)

    @property
    def mid(self) -> Optional[float]:
        if self.bid is None or self.ask is None:
            return self.bid or self.ask
        return (self.bid + self.ask) / 2


@dataclass
class Snapshot:
    profile: str = ""
    server_time: int = 0
    local_time: int = 0
    gmt_time: int = 0
    chart_symbol: str = ""
    lock_timeframes: list[str] = field(default_factory=list)
    settings: dict[str, Any] = field(default_factory=dict)
    rows: list[Row] = field(default_factory=list)
    raw: dict[str, Any] = field(default_factory=dict, repr=False)

    def row(self, symbol: str) -> Optional[Row]:
        return next((r for r in self.rows if r.symbol == symbol), None)

    @classmethod
    def from_dict(cls, d: dict[str, Any]) -> "Snapshot":
        if d.get("schema") != SNAPSHOT_SCHEMA:
            raise ValueError(f"unexpected snapshot schema {d.get('schema')!r}")
        rows = []
        for r in d.get("rows", []):
            s = r.get("setup", {}) or {}
            locks = r.get("locks", {}) or {}
            matrix = r.get("matrix", {}) or {}
            rows.append(Row(
                symbol=r["symbol"], digits=int(r.get("digits", 5)), bid=r.get("bid"), ask=r.get("ask"),
                setup=Setup(
                    state=int(s.get("state", 0)), side=int(s.get("side", 0)),
                    label=s.get("label") or SETUP_LABELS.get(int(s.get("state", 0)), ""),
                    reason=s.get("reason", ""), trigger=s.get("trigger", ""), brief=s.get("brief", ""),
                    event=int(s.get("event", 0) or 0), since=int(s.get("since", 0) or 0),
                    entry=s.get("entry"), stop=s.get("stop"), target=s.get("target")),
                lock_directions=list(locks.get("directions", [])),
                lock_opportunities=list(locks.get("opportunities", [])),
                full_opportunity=int(locks.get("full_opportunity", 0)), stage=int(locks.get("stage", 0)),
                bias=int(locks.get("bias", 0)), ready=bool(locks.get("ready", False)),
                matrix_pct=matrix.get("pct"), color_code=int(matrix.get("color_code", 0) or 0),
                conflict=bool(matrix.get("conflict", False)), matrix_side=int(matrix.get("side", 0) or 0),
                quality=matrix.get("quality"), error=r.get("error", "")))
        return cls(profile=d.get("profile", ""), server_time=int(d.get("server_time", 0)),
                   local_time=int(d.get("local_time", 0)), gmt_time=int(d.get("gmt_time", 0)),
                   chart_symbol=d.get("chart_symbol", ""), lock_timeframes=list(d.get("lock_timeframes", [])),
                   settings=dict(d.get("settings", {})), rows=rows, raw=d)


@dataclass
class SymbolSpec:
    digits: int = 5
    point: float = 0.00001
    tick_value: float = 0.0
    tick_size: float = 0.0
    vol_min: float = 0.01
    vol_step: float = 0.01
    vol_max: float = 100.0
    spread_points: int = 0
    candles: list[list[float]] = field(default_factory=list)  # newest first: [time, o, h, l, c]


@dataclass
class Position:
    ticket: int
    symbol: str
    side: int
    volume: float
    open_price: float
    price: float
    sl: float
    tp: float
    profit: float
    open_time: int
    magic: int = 0
    comment: str = ""
    tick_value: float = 0.0
    tick_size: float = 0.0
    swap: float = 0.0


@dataclass
class Account:
    currency: str = "USD"
    balance: float = 0.0
    equity: float = 0.0
    free_margin: float = 0.0
    trading_allowed: bool = False
    magic: int = 0
    server_time: int = 0
    gmt_time: int = 0
    stop_tf: str = "H2"
    positions: list[Position] = field(default_factory=list)
    symbols: dict[str, SymbolSpec] = field(default_factory=dict)
    deals: list[dict[str, Any]] = field(default_factory=list)

    @classmethod
    def from_dict(cls, d: dict[str, Any]) -> "Account":
        if d.get("schema") != ACCOUNT_SCHEMA:
            raise ValueError(f"unexpected account schema {d.get('schema')!r}")
        a = d.get("account", {})
        pos_fields = Position.__dataclass_fields__
        spec_fields = SymbolSpec.__dataclass_fields__
        return cls(
            currency=a.get("currency", "USD"), balance=float(a.get("balance", 0)), equity=float(a.get("equity", 0)),
            free_margin=float(a.get("free_margin", 0)), trading_allowed=bool(d.get("trading_allowed", False)),
            magic=int(d.get("magic", 0)), server_time=int(d.get("server_time", 0)), gmt_time=int(d.get("gmt_time", 0)),
            stop_tf=d.get("stop_tf", "H2"),
            positions=[Position(**{k: v for k, v in p.items() if k in pos_fields}) for p in d.get("positions", [])],
            symbols={k: SymbolSpec(**{f: v for f, v in s.items() if f in spec_fields}) for k, s in d.get("symbols", {}).items()},
            deals=list(d.get("deals", [])))
