"""Python client for the App Harness Windows UI automation bridge."""

from app_harness.bridge import AppHarnessBridge, AppHarnessError
from app_harness.models import Element, Rect, Snapshot, Window

__version__ = "0.1.0"

__all__ = [
    "AppHarnessBridge",
    "AppHarnessError",
    "Element",
    "Rect",
    "Snapshot",
    "Window",
    "__version__",
]
