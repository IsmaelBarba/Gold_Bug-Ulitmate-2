"""Modules: each one reads the shared context and returns one dashboard panel.

To add a module: subclass `Module`, give it a `key`, implement `update`, and
add it to REGISTRY below (and to config `dashboard.layout` to show it).
"""
from .alerts import AlertsModule
from .analyst import AnalystModule
from .budget import BudgetModule
from .currency_meter import CurrencyMeterModule
from .decision_aid import DecisionAidModule
from .entry_timer import EntryTimerModule
from .execution import ExecutionModule
from .judgement import JudgementModule
from .exit_planner import ExitPlannerModule
from .indicator_options import IndicatorOptionsModule
from .news import NewsModule
from .risk import RiskModule
from .scanner import ScannerModule
from .time_machine import TimeMachineModule
from .tools import ToolsModule
from .traders import TradersModule

# Order matters: later modules read what earlier ones published.
REGISTRY = [
    ScannerModule, IndicatorOptionsModule, CurrencyMeterModule, NewsModule, EntryTimerModule, BudgetModule, AnalystModule,
    RiskModule, JudgementModule, DecisionAidModule, ExitPlannerModule, ExecutionModule, AlertsModule, TradersModule, TimeMachineModule, ToolsModule,
]
