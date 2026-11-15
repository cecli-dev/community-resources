"""Optional FastMCP server exposing App Harness operations as tools.

Install the optional dependency with ``pip install 'app-harness[mcp]'``. The
module imports ``mcp`` lazily so the core client keeps working without it.
"""

from __future__ import annotations

import sys
from dataclasses import asdict
from typing import Any

from app_harness.bridge import AppHarnessBridge


def create_server(bridge: AppHarnessBridge | None = None) -> Any:
    """Create a FastMCP server bound to a bridge."""
    fast_mcp = _import_fastmcp()
    server = fast_mcp("app-harness")
    bridge = bridge or AppHarnessBridge()

    @server.tool()
    def list_windows() -> list[dict[str, Any]]:
        """List top-level application windows."""
        return [asdict(window) for window in bridge.list_windows()]

    @server.tool()
    def snapshot(
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        max_depth: int = 8,
        max_elements: int = 1200,
        include_offscreen: bool = False,
    ) -> dict[str, Any]:
        """Capture a window and its flattened UI Automation tree."""
        return asdict(
            bridge.snapshot(
                handle=handle,
                title=title,
                process=process,
                max_depth=max_depth,
                max_elements=max_elements,
                include_offscreen=include_offscreen,
            )
        )

    @server.tool()
    def screenshot(
        path: str | None = None,
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        mode: str = "window",
    ) -> dict[str, Any]:
        """Save a screenshot and return its path and dimensions."""
        return bridge.screenshot(handle=handle, title=title, process=process, path=path, mode=mode)

    @server.tool()
    def invoke(
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        runtime_id: str | None = None,
        automation_id: str | None = None,
        name: str | None = None,
        control_type: str | None = None,
        pattern: str = "Invoke",
    ) -> dict[str, Any]:
        """Invoke an element with the requested automation pattern."""
        return bridge.invoke(
            handle=handle,
            title=title,
            process=process,
            runtime_id=runtime_id,
            automation_id=automation_id,
            name=name,
            control_type=control_type,
            pattern=pattern,
        )

    @server.tool()
    def set_value(
        value: Any,
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        runtime_id: str | None = None,
        automation_id: str | None = None,
        name: str | None = None,
        control_type: str | None = None,
    ) -> dict[str, Any]:
        """Set an element value."""
        return bridge.set_value(
            value,
            handle=handle,
            title=title,
            process=process,
            runtime_id=runtime_id,
            automation_id=automation_id,
            name=name,
            control_type=control_type,
        )

    @server.tool()
    def get_value(
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        runtime_id: str | None = None,
        automation_id: str | None = None,
        name: str | None = None,
        control_type: str | None = None,
    ) -> dict[str, Any]:
        """Read an element value."""
        return bridge.get_value(
            handle=handle,
            title=title,
            process=process,
            runtime_id=runtime_id,
            automation_id=automation_id,
            name=name,
            control_type=control_type,
        )

    @server.tool()
    def click(
        x: int,
        y: int,
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        button: str = "left",
        absolute: bool = False,
    ) -> dict[str, Any]:
        """Click window-relative or absolute coordinates."""
        return bridge.click(
            x, y, handle=handle, title=title, process=process, button=button, absolute=absolute
        )

    @server.tool()
    def send_keys(
        keys: str,
        handle: str | None = None,
        title: str | None = None,
        process: str | None = None,
        focus: bool = True,
    ) -> dict[str, Any]:
        """Send a keystroke sequence to a window."""
        return bridge.send_keys(keys, handle=handle, title=title, process=process, focus=focus)

    @server.tool()
    def excel_open(path: str) -> dict[str, Any]:
        """Open an Excel workbook."""
        return bridge.excel_open(path)

    @server.tool()
    def excel_info(workbook: str | None = None, path: str | None = None) -> dict[str, Any]:
        """Return workbook metadata."""
        return bridge.excel_info(workbook=workbook, path=path)

    @server.tool()
    def excel_read(
        workbook: str | None = None,
        sheet: str | None = None,
        range_: str | None = None,
        path: str | None = None,
    ) -> dict[str, Any]:
        """Read values from a worksheet range."""
        return bridge.excel_read(workbook=workbook, sheet=sheet, range_=range_, path=path)

    @server.tool()
    def excel_write(
        values: Any,
        workbook: str | None = None,
        sheet: str | None = None,
        range_: str | None = None,
        path: str | None = None,
    ) -> dict[str, Any]:
        """Write a two-dimensional value array to a worksheet range."""
        return bridge.excel_write(
            workbook=workbook,
            sheet=sheet,
            range_=range_,
            values=values,
            path=path,
        )

    @server.tool()
    def excel_save(workbook: str | None = None, path: str | None = None) -> dict[str, Any]:
        """Save a workbook."""
        return bridge.excel_save(workbook=workbook, path=path)

    @server.tool()
    def excel_close(
        workbook: str | None = None,
        path: str | None = None,
        save: bool | None = None,
        quit: bool | None = None,
    ) -> dict[str, Any]:
        """Close a workbook and optionally quit Excel."""
        return bridge.excel_close(workbook=workbook, path=path, save=save, quit=quit)

    @server.tool()
    def excel_recalculate(workbook: str | None = None, path: str | None = None) -> dict[str, Any]:
        """Recalculate a workbook."""
        return bridge.excel_recalculate(workbook=workbook, path=path)

    return server


def main() -> int:
    """Run the FastMCP server over stdio."""
    try:
        server = create_server()
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    server.run()
    return 0


def _import_fastmcp() -> Any:
    try:
        from mcp.server.fastmcp import FastMCP
    except ImportError as exc:
        raise RuntimeError(
            "The 'mcp' package is required for the MCP server. "
            "Install it with: pip install 'app-harness[mcp]'"
        ) from exc

    return FastMCP


if __name__ == "__main__":
    raise SystemExit(main())
