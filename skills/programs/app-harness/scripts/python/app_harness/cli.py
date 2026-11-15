"""Command-line interface for App Harness."""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
from dataclasses import asdict, is_dataclass
from datetime import datetime
from pathlib import Path
from typing import Any

from app_harness.bridge import AppHarnessBridge, AppHarnessError
from app_harness.models import Snapshot, Window


def main(argv: list[str] | None = None) -> int:
    """Run the CLI and return a process exit code."""
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.command == "mcp":
        return _run_mcp()

    try:
        bridge = AppHarnessBridge()
        result = _dispatch(args, bridge)
    except AppHarnessError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("error: interrupted", file=sys.stderr)
        return 130
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    _render(args, result)
    return 0


def build_parser() -> argparse.ArgumentParser:
    """Build the argument parser with every supported subcommand."""
    parser = argparse.ArgumentParser(
        prog="app-harness",
        description="Drive Windows applications through the App Harness bridge.",
    )
    parser.add_argument(
        "--json", dest="json_output", action="store_true", help="Emit JSON instead of text"
    )
    subparsers = parser.add_subparsers(dest="command", required=True, metavar="command")

    windows = subparsers.add_parser("windows", help="List top-level windows")
    _add_json_flag(windows)

    snapshot = subparsers.add_parser("snapshot", help="Capture a window and its element tree")
    _add_selector_options(snapshot)
    snapshot.add_argument("--max-depth", type=int, default=8, help="Maximum tree depth")
    snapshot.add_argument("--max-elements", type=int, default=1200, help="Maximum element count")
    snapshot.add_argument(
        "--include-offscreen", action="store_true", help="Include offscreen elements"
    )
    _add_json_flag(snapshot)

    screenshot = subparsers.add_parser("screenshot", help="Save a window or screen screenshot")
    _add_selector_options(screenshot)
    screenshot.add_argument("--path", help="Output image path")
    screenshot.add_argument(
        "--mode", choices=("window", "screen"), default="window", help="Capture mode"
    )
    _add_json_flag(screenshot)

    invoke = subparsers.add_parser("invoke", help="Invoke an element")
    _add_selector_options(invoke)
    _add_element_options(invoke)
    invoke.add_argument("--pattern", default="Invoke", help="Automation pattern to invoke")
    _add_json_flag(invoke)

    set_value = subparsers.add_parser("set-value", help="Set an element value")
    _add_selector_options(set_value)
    _add_element_options(set_value)
    set_value.add_argument("--value", required=True, help="Value to set")
    _add_json_flag(set_value)

    get_value = subparsers.add_parser("get-value", help="Read an element value")
    _add_selector_options(get_value)
    _add_element_options(get_value)
    _add_json_flag(get_value)

    click = subparsers.add_parser("click", help="Click a window coordinate")
    _add_selector_options(click)
    click.add_argument("--x", type=int, required=True, help="X coordinate")
    click.add_argument("--y", type=int, required=True, help="Y coordinate")
    click.add_argument(
        "--button", choices=("left", "right", "middle"), default="left", help="Mouse button"
    )
    click.add_argument(
        "--absolute", action="store_true", help="Treat coordinates as screen coordinates"
    )
    _add_json_flag(click)

    keys = subparsers.add_parser("keys", help="Send keystrokes to a window")
    _add_selector_options(keys)
    keys.add_argument("--keys", required=True, help="Keystroke sequence, for example ^s")
    keys.add_argument(
        "--no-focus", dest="focus", action="store_false", help="Do not focus the window first"
    )
    keys.set_defaults(focus=True)
    _add_json_flag(keys)

    excel = subparsers.add_parser("excel", help="Work with Excel workbooks")
    _add_json_flag(excel)
    excel_subparsers = excel.add_subparsers(dest="excel_command", required=True, metavar="action")
    _add_excel_parsers(excel_subparsers)

    mcp = subparsers.add_parser("mcp", help="Run the optional FastMCP server")
    mcp.add_argument(
        "--json",
        dest="json_output",
        action="store_true",
        default=argparse.SUPPRESS,
        help=argparse.SUPPRESS,
    )

    return parser


def _dispatch(args: argparse.Namespace, bridge: AppHarnessBridge) -> Any:
    if args.command == "windows":
        return bridge.list_windows()

    if args.command == "snapshot":
        return bridge.snapshot(
            handle=args.handle,
            title=args.title,
            process=args.process,
            max_depth=args.max_depth,
            max_elements=args.max_elements,
            include_offscreen=args.include_offscreen,
        )

    if args.command == "screenshot":
        return bridge.screenshot(
            handle=args.handle,
            title=args.title,
            process=args.process,
            path=args.path or _default_screenshot_path(),
            mode=args.mode,
        )

    if args.command == "invoke":
        return bridge.invoke(
            handle=args.handle,
            title=args.title,
            process=args.process,
            runtime_id=args.runtime_id,
            automation_id=args.automation_id,
            name=args.name,
            control_type=args.control_type,
            pattern=args.pattern,
        )

    if args.command == "set-value":
        return bridge.set_value(
            args.value,
            handle=args.handle,
            title=args.title,
            process=args.process,
            runtime_id=args.runtime_id,
            automation_id=args.automation_id,
            name=args.name,
            control_type=args.control_type,
        )

    if args.command == "get-value":
        return bridge.get_value(
            handle=args.handle,
            title=args.title,
            process=args.process,
            runtime_id=args.runtime_id,
            automation_id=args.automation_id,
            name=args.name,
            control_type=args.control_type,
        )

    if args.command == "click":
        return bridge.click(
            args.x,
            args.y,
            handle=args.handle,
            title=args.title,
            process=args.process,
            button=args.button,
            absolute=args.absolute,
        )

    if args.command == "keys":
        return bridge.send_keys(
            args.keys,
            handle=args.handle,
            title=args.title,
            process=args.process,
            focus=args.focus,
        )

    if args.command == "excel":
        return _dispatch_excel(args, bridge)

    raise ValueError(f"Unknown command: {args.command}")


def _dispatch_excel(args: argparse.Namespace, bridge: AppHarnessBridge) -> dict[str, Any]:
    action = args.excel_command
    if action == "open":
        return bridge.excel_open(args.path)

    if action == "info":
        return bridge.excel_info(workbook=args.workbook, path=args.path)

    if action == "read":
        return bridge.excel_read(
            workbook=args.workbook, sheet=args.sheet, range_=args.range_, path=args.path
        )

    if action == "write":
        return bridge.excel_write(
            workbook=args.workbook,
            sheet=args.sheet,
            range_=args.range_,
            values=_read_values(args),
            path=args.path,
        )

    if action == "save":
        return bridge.excel_save(workbook=args.workbook, path=args.path)

    if action == "close":
        return bridge.excel_close(
            workbook=args.workbook, path=args.path, save=args.save, quit=args.quit
        )

    raise ValueError(f"Unknown Excel action: {action}")


def _add_excel_parsers(subparsers: argparse._SubParsersAction) -> None:
    open_parser = subparsers.add_parser("open", help="Open a workbook")
    open_parser.add_argument("--path", required=True, help="Workbook path")
    _add_json_flag(open_parser)

    info_parser = subparsers.add_parser("info", help="Show workbook metadata")
    _add_workbook_options(info_parser)
    _add_json_flag(info_parser)

    read_parser = subparsers.add_parser("read", help="Read a range")
    _add_workbook_options(read_parser)
    read_parser.add_argument("--sheet", help="Sheet name")
    read_parser.add_argument("--range", dest="range_", help="Range, for example A1:C3")
    _add_json_flag(read_parser)

    write_parser = subparsers.add_parser("write", help="Write a range")
    _add_workbook_options(write_parser)
    write_parser.add_argument("--sheet", help="Sheet name")
    write_parser.add_argument("--range", dest="range_", help="Range, for example A1:C3")
    values_group = write_parser.add_mutually_exclusive_group(required=True)
    values_group.add_argument("--values-json", help="Two-dimensional JSON array")
    values_group.add_argument(
        "--values-file", help="Path to a JSON file containing a two-dimensional array"
    )
    _add_json_flag(write_parser)

    save_parser = subparsers.add_parser("save", help="Save a workbook")
    _add_workbook_options(save_parser)
    _add_json_flag(save_parser)

    close_parser = subparsers.add_parser("close", help="Close a workbook")
    _add_workbook_options(close_parser)
    close_parser.add_argument(
        "--save", action="store_true", default=None, help="Save before closing"
    )
    close_parser.add_argument(
        "--quit", action="store_true", default=None, help="Quit Excel after closing"
    )
    _add_json_flag(close_parser)


def _render(args: argparse.Namespace, result: Any) -> None:
    if getattr(args, "json_output", False):
        print(json.dumps(_to_jsonable(result), indent=2, ensure_ascii=False))
        return

    if args.command == "windows":
        _print_windows(result)
        return

    if args.command == "snapshot":
        _print_snapshot(result)
        return

    if args.command == "screenshot":
        print(result.get("path", "") if isinstance(result, dict) else result)
        return

    if args.command == "get-value":
        _print_value(result)
        return

    print(json.dumps(_to_jsonable(result), indent=2, ensure_ascii=False))


def _run_mcp() -> int:
    try:
        from app_harness.mcp_server import main as mcp_main
    except ImportError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    try:
        return mcp_main()
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


def _add_element_options(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--runtime-id", help="UI Automation runtime id")
    parser.add_argument("--automation-id", help="Automation id")
    parser.add_argument("--name", help="Element name")
    parser.add_argument("--control-type", help="Element control type")


def _add_json_flag(parser: argparse.ArgumentParser, suppress: bool = True) -> None:
    default = argparse.SUPPRESS if suppress else False
    parser.add_argument(
        "--json",
        dest="json_output",
        action="store_true",
        default=default,
        help="Emit JSON instead of text",
    )


def _add_selector_options(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--handle", help="Window handle")
    parser.add_argument("--title", help="Window title substring")
    parser.add_argument("--process", help="Process name, for example EXCEL.EXE")


def _add_workbook_options(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--workbook", help="Workbook name or path")
    parser.add_argument("--path", help="Workbook path")


def _default_screenshot_path() -> str:
    timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    return str(Path(tempfile.gettempdir()) / f"app-harness-{timestamp}.png")


def _print_snapshot(snapshot: Snapshot) -> None:
    if snapshot.window is not None:
        print(f"window\t{snapshot.window.handle}\t{snapshot.window.title or ''}")

    for element in snapshot.elements:
        indent = "  " * max(element.depth, 0)
        print(
            f"{indent}{element.control_type or ''}\t{element.name or ''}\t"
            f"{element.automation_id or ''}\t{element.runtime_id or ''}"
        )

    if snapshot.truncated:
        print(f"truncated after {snapshot.element_count} elements")


def _print_value(result: Any) -> None:
    value = result.get("value") if isinstance(result, dict) else result
    if isinstance(value, (dict, list)):
        print(json.dumps(value, indent=2, ensure_ascii=False))
    elif value is None:
        print("")
    else:
        print(value)


def _print_windows(windows: list[Window]) -> None:
    for window in windows:
        print(f"{window.handle}\t{window.process_name or ''}\t{window.title or ''}")


def _read_values(args: argparse.Namespace) -> Any:
    if args.values_json is not None:
        return json.loads(args.values_json)

    return json.loads(Path(args.values_file).read_text(encoding="utf-8"))


def _to_jsonable(value: Any) -> Any:
    if is_dataclass(value):
        return asdict(value)

    if isinstance(value, (list, tuple)):
        return [_to_jsonable(item) for item in value]

    if isinstance(value, dict):
        return {str(key): _to_jsonable(item) for key, item in value.items()}

    return value


if __name__ == "__main__":
    raise SystemExit(main())
