"""Runs one cycle: read the source, run every module, collect alerts."""
from __future__ import annotations

import json
import threading
import time
import traceback
import urllib.request
from pathlib import Path

from .adapters import make_adapter
from .modules import REGISTRY
from .modules.base import Context


def load_config(root: Path, path: Path | None = None) -> dict:
    path = path or root / "config" / "settings.json"
    cfg = json.loads(path.read_text(encoding="utf-8"))
    local = root / "config" / "settings.local.json"  # personal overrides, git-ignored
    if local.exists():
        deep_merge(cfg, json.loads(local.read_text(encoding="utf-8")))
    return cfg


def deep_merge(base: dict, extra: dict) -> dict:
    for k, v in extra.items():
        if isinstance(v, dict) and isinstance(base.get(k), dict):
            deep_merge(base[k], v)
        else:
            base[k] = v
    return base


class Engine:
    def __init__(self, root: Path, config: dict):
        self.root, self.config = root, config
        self.adapter = make_adapter(config.get("source", {}), root)
        mods = config.get("modules", {})
        self.modules = [cls(mods.get(cls.key, {}), root) for cls in REGISTRY]
        self.modules = [m for m in self.modules if m.enabled]
        self.lock = threading.Lock()
        self.state: dict = {"panels": {}, "problems": ["Starting..."]}
        self.alert_history: list[dict] = []
        self.fired: dict[str, float] = {}
        self.ctx: Context | None = None

    def cycle(self) -> dict:
        with self.lock:
            snap, acct, problems = self.adapter.read()
            ctx = Context(root=self.root, config=self.config, adapter=self.adapter, snapshot=snap, account=acct, problems=problems)
            ctx.outputs["_alert_history"] = self.alert_history
            panels = {}
            for m in self.modules:
                try:
                    panels[m.key] = m.update(ctx)
                except Exception as exc:  # one broken module never takes the dashboard down
                    panels[m.key] = m.panel("alert", f"Module error: {exc}", [{"kind": "list", "items": [
                        {"text": line, "tone": "muted"} for line in traceback.format_exc().splitlines()[-4:]]}])
            self._alerts(ctx)
            ctx.outputs["_panels"] = panels
            self.ctx = ctx
            self.state = {
                "time": ctx.now, "source": self.adapter.name, "problems": problems,
                "profile": snap.profile if snap else "", "server_time": snap.server_time if snap else None,
                "layout": self.config.get("dashboard", {}).get("layout", []), "panels": panels,
                "alerts": self.alert_history[:20],
            }
            return self.state

    def _alerts(self, ctx: Context):
        hook = self.config.get("modules", {}).get("alerts", {}).get("webhook_url", "")
        live_keys = set()
        for n in ctx.notifications:
            live_keys.add(n["key"])
            if n["key"] in self.fired:
                continue
            self.fired[n["key"]] = ctx.now
            self.alert_history.insert(0, {"text": n["text"], "tone": n["level"], "time": n["time"], "source": n["source"]})
            if hook:
                threading.Thread(target=_post, args=(hook, n["text"]), daemon=True).start()
        # Forget keys that stopped firing an hour ago, so a later repeat alerts again.
        for k, t in list(self.fired.items()):
            if k not in live_keys and ctx.now - t > 3600:
                del self.fired[k]
        del self.alert_history[200:]

    def action(self, module_key: str, action: str, payload: dict) -> dict:
        with self.lock:
            mod = next((m for m in self.modules if m.key == module_key), None)
            if mod is None or self.ctx is None:
                return {"ok": False, "message": f"Unknown module {module_key}"}
            return mod.handle(self.ctx, action, payload or {})


def _post(url: str, text: str):
    try:
        req = urllib.request.Request(url, data=json.dumps({"text": text, "content": text}).encode(),
                                     headers={"Content-Type": "application/json"})
        urllib.request.urlopen(req, timeout=10).close()
    except Exception:
        pass


def run_loop(engine: Engine, stop: threading.Event):
    period = float(engine.config.get("server", {}).get("refresh_sec", 2))
    while not stop.is_set():
        engine.cycle()
        stop.wait(period)
