from __future__ import annotations

from typing import Optional

from ..contract import Account, Snapshot


class Adapter:
    """Interface every data source implements."""

    name = "base"
    can_trade = False

    def read(self) -> tuple[Optional[Snapshot], Optional[Account], list[str]]:
        """Return (snapshot, account, problems). Either object may be None."""
        raise NotImplementedError

    def send_command(self, command: dict) -> str:
        """Queue an order command for the bridge. Returns the command id."""
        raise RuntimeError(f"{self.name} adapter cannot send orders")

    def bars(self, symbols: list[str]) -> dict[str, list[list[float]]]:
        """Recent bars (oldest first, [time, o, h, l, c]) for the time machine's odds.
        May return only some symbols; the rest arrive on a later call."""
        return {}

    def poll_results(self) -> list[dict]:
        """Results the bridge wrote back since the last call."""
        return []
