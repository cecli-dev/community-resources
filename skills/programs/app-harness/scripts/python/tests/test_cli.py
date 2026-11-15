"""Unit tests for the App Harness CLI."""

import json
import subprocess
import sys
from pathlib import Path

import app_harness.cli as cli
import app_harness.mcp_server as mcp_server
import pytest
from app_harness.bridge import AppHarnessError
from app_harness.models import Element, Snapshot, Window


@pytest.fixture
def fake_bridge(monkeypatch):
    fake = FakeBridge()
    monkeypatch.setattr(cli, "AppHarnessBridge", lambda: fake)
    return fake


def test_parser_windows_command():
    args = cli.build_parser().parse_args(["windows"])

    assert args.command == "windows"
    assert args.json_output is False


def test_parser_snapshot_command():
    args = cli.build_parser().parse_args(
        [
            "snapshot",
            "--handle",
            "42",
            "--title",
            "Book1",
            "--process",
            "EXCEL.EXE",
            "--max-depth",
            "4",
            "--max-elements",
            "10",
            "--include-offscreen",
        ]
    )

    assert args.command == "snapshot"
    assert args.handle == "42"
    assert args.title == "Book1"
    assert args.process == "EXCEL.EXE"
    assert args.max_depth == 4
    assert args.max_elements == 10
    assert args.include_offscreen is True


def test_parser_screenshot_command():
    args = cli.build_parser().parse_args(["screenshot", "--path", "shot.png", "--mode", "screen"])

    assert args.command == "screenshot"
    assert args.path == "shot.png"
    assert args.mode == "screen"


def test_parser_element_commands():
    parser = cli.build_parser()
    invoke = parser.parse_args(
        ["invoke", "--handle", "1", "--runtime-id", "r1", "--pattern", "Toggle"]
    )
    set_value = parser.parse_args(["set-value", "--name", "Field", "--value", "hello"])
    get_value = parser.parse_args(["get-value", "--automation-id", "A1", "--control-type", "Edit"])

    assert invoke.command == "invoke"
    assert invoke.runtime_id == "r1"
    assert invoke.pattern == "Toggle"
    assert set_value.value == "hello"
    assert set_value.name == "Field"
    assert get_value.automation_id == "A1"
    assert get_value.control_type == "Edit"


def test_parser_click_and_keys():
    parser = cli.build_parser()
    click = parser.parse_args(
        ["click", "--handle", "1", "--x", "10", "--y", "20", "--button", "right", "--absolute"]
    )
    keys = parser.parse_args(["keys", "--handle", "1", "--keys", "^s", "--no-focus"])

    assert click.x == 10
    assert click.y == 20
    assert click.button == "right"
    assert click.absolute is True
    assert keys.keys == "^s"
    assert keys.focus is False


def test_parser_excel_commands():
    parser = cli.build_parser()
    opened = parser.parse_args(["excel", "open", "--path", "book.xlsx"])
    info = parser.parse_args(["excel", "info", "--workbook", "book.xlsx"])
    read = parser.parse_args(
        ["excel", "read", "--workbook", "book.xlsx", "--sheet", "Sheet1", "--range", "A1:B2"]
    )
    written = parser.parse_args(
        ["excel", "write", "--workbook", "book.xlsx", "--values-json", "[[1, 2]]"]
    )
    saved = parser.parse_args(["excel", "save", "--workbook", "book.xlsx", "--path", "out.xlsx"])
    closed = parser.parse_args(["excel", "close", "--workbook", "book.xlsx", "--save", "--quit"])

    assert opened.excel_command == "open"
    assert opened.path == "book.xlsx"
    assert info.excel_command == "info"
    assert read.sheet == "Sheet1"
    assert read.range_ == "A1:B2"
    assert written.values_json == "[[1, 2]]"
    assert saved.path == "out.xlsx"
    assert closed.save is True
    assert closed.quit is True


def test_parser_excel_write_requires_values():
    parser = cli.build_parser()

    with pytest.raises(SystemExit) as exc_info:
        parser.parse_args(["excel", "write", "--workbook", "book.xlsx"])

    assert exc_info.value.code == 2


def test_parser_click_requires_coordinates():
    parser = cli.build_parser()

    with pytest.raises(SystemExit) as exc_info:
        parser.parse_args(["click", "--x", "10"])

    assert exc_info.value.code == 2


def test_json_flag_positions():
    parser = cli.build_parser()

    assert parser.parse_args(["--json", "windows"]).json_output is True
    assert parser.parse_args(["windows", "--json"]).json_output is True
    assert parser.parse_args(["excel", "--json", "open", "--path", "book.xlsx"]).json_output is True
    assert parser.parse_args(["excel", "open", "--path", "book.xlsx", "--json"]).json_output is True
    assert parser.parse_args(["windows"]).json_output is False


def test_parser_mcp_command():
    args = cli.build_parser().parse_args(["mcp"])

    assert args.command == "mcp"


def test_main_windows_human(fake_bridge, capsys):
    assert cli.main(["windows"]) == 0

    output = capsys.readouterr().out
    assert "1\tEXCEL.EXE\tBook1" in output


def test_main_windows_json(fake_bridge, capsys):
    assert cli.main(["--json", "windows"]) == 0

    output = json.loads(capsys.readouterr().out)
    assert output[0]["handle"] == "1"
    assert output[0]["title"] == "Book1"


def test_main_snapshot_tree(fake_bridge, capsys):
    assert cli.main(["snapshot", "--handle", "1"]) == 0

    output = capsys.readouterr().out
    assert "window\t1\tBook1" in output
    assert "  Button\tSave\tbtn\tr1" in output
    assert "truncated" not in output


def test_main_screenshot_prints_path(fake_bridge, capsys):
    assert cli.main(["screenshot", "--handle", "1", "--path", "shot.png"]) == 0

    assert capsys.readouterr().out.strip() == "shot.png"


def test_main_get_value_prints_raw(fake_bridge, capsys):
    assert cli.main(["get-value", "--handle", "1", "--name", "A1"]) == 0

    assert capsys.readouterr().out.strip() == "A1"


def test_main_excel_write_values_file(fake_bridge, tmp_path):
    values_file = tmp_path / "values.json"
    values_file.write_text("[[1, 2], [3, 4]]", encoding="utf-8")

    result = cli.main(
        [
            "excel",
            "write",
            "--workbook",
            "book.xlsx",
            "--sheet",
            "Sheet1",
            "--range",
            "A1:B2",
            "--values-file",
            str(values_file),
        ]
    )

    assert result == 0
    name, kwargs = fake_bridge.calls[-1]
    assert name == "excel_write"
    assert kwargs["values"] == [[1, 2], [3, 4]]
    assert kwargs["range_"] == "A1:B2"


def test_main_excel_read(fake_bridge, capsys):
    assert cli.main(["excel", "read", "--workbook", "book.xlsx", "--range", "A1:B2"]) == 0

    name, kwargs = fake_bridge.calls[-1]
    assert name == "excel_read"
    assert kwargs["workbook"] == "book.xlsx"
    assert kwargs["range_"] == "A1:B2"
    assert json.loads(capsys.readouterr().out)["ok"] is True


def test_main_returns_nonzero_on_bridge_error(fake_bridge, monkeypatch, capsys):
    def fail():
        raise AppHarnessError("list_windows", "uia_error", "No windows")

    monkeypatch.setattr(fake_bridge, "list_windows", fail)

    assert cli.main(["windows"]) == 1
    assert "error:" in capsys.readouterr().err


def test_main_returns_nonzero_on_unexpected_error(fake_bridge, monkeypatch, capsys):
    def fail():
        raise RuntimeError("boom")

    monkeypatch.setattr(fake_bridge, "list_windows", fail)

    assert cli.main(["windows"]) == 1
    assert "boom" in capsys.readouterr().err


def test_main_delegates_mcp(monkeypatch):
    monkeypatch.setattr(mcp_server, "main", lambda: 0)

    assert cli.main(["mcp"]) == 0


def test_python_module_help():
    package_root = Path(__file__).resolve().parents[1]

    result = subprocess.run(
        [sys.executable, "-m", "app_harness", "--help"],
        cwd=package_root,
        capture_output=True,
        text=True,
        timeout=30,
    )

    assert result.returncode == 0
    assert "windows" in result.stdout
    assert "snapshot" in result.stdout


class FakeBridge:
    def __init__(self):
        self.calls = []

    def list_windows(self):
        return [Window(handle="1", process_name="EXCEL.EXE", title="Book1")]

    def snapshot(self, **kwargs):
        self.calls.append(("snapshot", kwargs))
        return Snapshot(
            window=Window(handle="1", title="Book1"),
            elements=[
                Element(
                    depth=1,
                    control_type="Button",
                    name="Save",
                    automation_id="btn",
                    runtime_id="r1",
                )
            ],
        )

    def screenshot(self, **kwargs):
        self.calls.append(("screenshot", kwargs))
        return {"path": kwargs.get("path"), "width": 100, "height": 50}

    def invoke(self, **kwargs):
        self.calls.append(("invoke", kwargs))
        return {"invoked": True}

    def set_value(self, value, **kwargs):
        self.calls.append(("set_value", {**kwargs, "value": value}))
        return {"set": True}

    def get_value(self, **kwargs):
        self.calls.append(("get_value", kwargs))
        return {"value": "A1", "element": {}}

    def click(self, x, y, **kwargs):
        self.calls.append(("click", {**kwargs, "x": x, "y": y}))
        return {"clicked": True}

    def send_keys(self, keys, **kwargs):
        self.calls.append(("send_keys", {**kwargs, "keys": keys}))
        return {"sent": True}

    def excel_open(self, path):
        self.calls.append(("excel_open", {"path": path}))
        return {"ok": True}

    def excel_info(self, **kwargs):
        self.calls.append(("excel_info", kwargs))
        return {"ok": True}

    def excel_read(self, **kwargs):
        self.calls.append(("excel_read", kwargs))
        return {"ok": True}

    def excel_write(self, **kwargs):
        self.calls.append(("excel_write", kwargs))
        return {"ok": True}

    def excel_save(self, **kwargs):
        self.calls.append(("excel_save", kwargs))
        return {"ok": True}

    def excel_close(self, **kwargs):
        self.calls.append(("excel_close", kwargs))
        return {"ok": True}
