"""GoldBug Ultimate 2 trading system.

Pipeline:  indicator export / bridge EA  ->  adapter  ->  modules  ->  dashboard.
Only `contract.py` and the adapters know how the indicator looks. Modules see
plain `Snapshot` / `Account` objects, so the dashboard indicator can change
without rewriting the modules.
"""
__version__ = "0.1.0"
