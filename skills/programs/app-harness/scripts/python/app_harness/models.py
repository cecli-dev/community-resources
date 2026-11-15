"""Data models for App Harness bridge responses.

Every model exposes ``from_dict`` and tolerates incomplete or null fields so
callers can consume responses from older PowerShell adapters without crashing.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any


@dataclass
class Rect:
    """A screen-space rectangle."""

    left: int = 0
    top: int = 0
    width: int = 0
    height: int = 0

    @classmethod
    def from_dict(cls, data: dict[str, Any] | None) -> Rect:
        """Build a rectangle from a bridge payload."""
        data = data or {}
        return cls(
            left=_as_int(data.get("left")),
            top=_as_int(data.get("top")),
            width=_as_int(data.get("width")),
            height=_as_int(data.get("height")),
        )

    @property
    def right(self) -> int:
        """Right edge of the rectangle."""
        return self.left + self.width

    @property
    def bottom(self) -> int:
        """Bottom edge of the rectangle."""
        return self.top + self.height


@dataclass
class Window:
    """A top-level application window."""

    handle: str = ""
    process_id: int | None = None
    process_name: str | None = None
    title: str | None = None
    class_name: str | None = None
    bounds: Rect | None = None
    foreground: bool = False
    enabled: bool = True

    @classmethod
    def from_dict(cls, data: dict[str, Any] | None) -> Window:
        """Build a window from a bridge payload."""
        data = data or {}
        return cls(
            handle=_as_str(data.get("handle")),
            process_id=_as_optional_int(data.get("process_id")),
            process_name=_as_optional_str(data.get("process_name")),
            title=_as_optional_str(data.get("title")),
            class_name=_as_optional_str(data.get("class_name")),
            bounds=_as_rect(data.get("bounds")),
            foreground=_as_bool(data.get("foreground")),
            enabled=_as_bool(data.get("enabled"), default=True),
        )


@dataclass
class Element:
    """A UI Automation element inside a window snapshot."""

    id: str | None = None
    runtime_id: str | None = None
    parent_id: str | None = None
    depth: int = 0
    index: int = 0
    control_type: str | None = None
    name: str | None = None
    automation_id: str | None = None
    class_name: str | None = None
    value: Any = None
    enabled: bool = True
    offscreen: bool = False
    bounds: Rect | None = None
    patterns: list[str] = field(default_factory=list)

    @classmethod
    def from_dict(cls, data: dict[str, Any] | None) -> Element:
        """Build an element from a bridge payload."""
        data = data or {}
        return cls(
            id=_as_optional_str(data.get("id")),
            runtime_id=_as_optional_str(data.get("runtime_id")),
            parent_id=_as_optional_str(data.get("parent_id")),
            depth=_as_int(data.get("depth")),
            index=_as_int(data.get("index")),
            control_type=_as_optional_str(data.get("control_type")),
            name=_as_optional_str(data.get("name")),
            automation_id=_as_optional_str(data.get("automation_id")),
            class_name=_as_optional_str(data.get("class_name")),
            value=data.get("value"),
            enabled=_as_bool(data.get("enabled"), default=True),
            offscreen=_as_bool(data.get("offscreen")),
            bounds=_as_rect(data.get("bounds")),
            patterns=_as_str_list(data.get("patterns")),
        )


@dataclass
class Snapshot:
    """A window together with its flattened element tree."""

    window: Window | None = None
    elements: list[Element] = field(default_factory=list)
    truncated: bool = False
    element_count: int = 0

    @classmethod
    def from_dict(cls, data: dict[str, Any] | None) -> Snapshot:
        """Build a snapshot from a bridge payload."""
        data = data or {}
        elements = [_as_element(item) for item in data.get("elements") or []]
        window_data = data.get("window")
        element_count = _as_optional_int(data.get("element_count"))
        return cls(
            window=Window.from_dict(window_data) if isinstance(window_data, dict) else None,
            elements=elements,
            truncated=_as_bool(data.get("truncated")),
            element_count=element_count if element_count is not None else len(elements),
        )


def _as_element(data: Any) -> Element:
    return Element.from_dict(data if isinstance(data, dict) else {})


def _as_rect(data: Any) -> Rect | None:
    if isinstance(data, dict):
        return Rect.from_dict(data)

    return None


def _as_bool(value: Any, default: bool = False) -> bool:
    if value is None:
        return default

    if isinstance(value, str):
        return value.strip().lower() in {"1", "true", "yes", "on"}

    return bool(value)


def _as_int(value: Any, default: int = 0) -> int:
    converted = _as_optional_int(value)
    return default if converted is None else converted


def _as_optional_int(value: Any) -> int | None:
    if value is None or isinstance(value, bool):
        return None

    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _as_str(value: Any, default: str = "") -> str:
    converted = _as_optional_str(value)
    return default if converted is None else converted


def _as_optional_str(value: Any) -> str | None:
    if value is None:
        return None

    return str(value)


def _as_str_list(value: Any) -> list[str]:
    if not isinstance(value, (list, tuple)):
        return []

    return [str(item) for item in value if item is not None]
