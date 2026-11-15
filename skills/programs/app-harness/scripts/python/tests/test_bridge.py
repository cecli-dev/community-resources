"""Unit tests for the App Harness subprocess bridge."""

import json
import subprocess

import app_harness.bridge as bridge_module
import pytest
from app_harness.bridge import (
    AppHarnessBridge,
    AppHarnessError,
    build_command,
    convert_payload_paths,
    parse_last_json_object,
    resolve_powershell,
    resolve_script,
    should_convert_path,
    to_windows_path,
)


@pytest.fixture
def fake_bridge(tmp_path, monkeypatch):
    script = tmp_path / "AppHarness.ps1"
    script.write_text("# fake dispatcher")
    monkeypatch.setattr(bridge_module, "to_windows_path", lambda path: path)
    return AppHarnessBridge(powershell="powershell.exe", script=str(script))


def test_run_builds_command_and_returns_data(monkeypatch, fake_bridge):
    calls = []

    def fake_run(command, **kwargs):
        calls.append((command, kwargs))
        return completed('{"ok": true, "action": "snapshot", "data": {"elements": []}}')

    monkeypatch.setattr(bridge_module.subprocess, "run", fake_run)
    result = fake_bridge.run("snapshot", {"handle": 123})

    assert result == {"elements": []}
    command, kwargs = calls[0]
    assert command[:5] == ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File"]
    assert command[6:8] == ["-Action", "snapshot"]
    assert json.loads(command[9]) == {"handle": "123"}
    assert kwargs["capture_output"] is True
    assert kwargs["text"] is True
    assert kwargs["timeout"] == 120.0


def test_run_returns_last_json_object(monkeypatch, fake_bridge):
    stdout = 'starting\n{"ok": true, "data": {"one": 1}}\n{"ok": true, "data": {"two": 2}}'
    monkeypatch.setattr(bridge_module.subprocess, "run", lambda *args, **kwargs: completed(stdout))

    assert fake_bridge.run("list_windows") == {"two": 2}


def test_run_raises_bridge_error(monkeypatch, fake_bridge):
    stdout = json.dumps(
        {
            "ok": False,
            "action": "snapshot",
            "error": {"type": "uia_error", "message": "No window", "detail": "handle 1 missing"},
        }
    )
    monkeypatch.setattr(bridge_module.subprocess, "run", lambda *args, **kwargs: completed(stdout))

    with pytest.raises(AppHarnessError) as exc_info:
        fake_bridge.run("snapshot", {"handle": "1"})

    error = exc_info.value
    assert error.action == "snapshot"
    assert error.error_type == "uia_error"
    assert error.message == "No window"
    assert error.detail == "handle 1 missing"
    assert "No window" in str(error)


def test_run_raises_on_invalid_json(monkeypatch, fake_bridge):
    monkeypatch.setattr(
        bridge_module.subprocess,
        "run",
        lambda *args, **kwargs: completed("not json", stderr="dispatcher exploded", returncode=1),
    )

    with pytest.raises(AppHarnessError) as exc_info:
        fake_bridge.run("snapshot")

    error = exc_info.value
    assert error.error_type == "invalid_response"
    assert error.stdout == "not json"
    assert error.stderr == "dispatcher exploded"
    assert error.returncode == 1
    assert "dispatcher exploded" in str(error)


def test_run_raises_on_nonzero_exit(monkeypatch, fake_bridge):
    stdout = '{"ok": true, "data": {}}'
    monkeypatch.setattr(
        bridge_module.subprocess, "run", lambda *args, **kwargs: completed(stdout, returncode=2)
    )

    with pytest.raises(AppHarnessError) as exc_info:
        fake_bridge.run("list_windows")

    assert exc_info.value.error_type == "bridge_error"
    assert exc_info.value.returncode == 2


def test_run_reports_timeout(monkeypatch, fake_bridge):
    def fake_run(*args, **kwargs):
        raise subprocess.TimeoutExpired(cmd="powershell.exe", timeout=1)

    monkeypatch.setattr(bridge_module.subprocess, "run", fake_run)

    with pytest.raises(AppHarnessError) as exc_info:
        fake_bridge.run("list_windows")

    assert exc_info.value.error_type == "timeout"


def test_payload_path_conversion(monkeypatch):
    seen = []

    def fake_to_windows(path):
        seen.append(path)
        return f"C:\\converted\\{path.rsplit('/', 1)[-1]}"

    monkeypatch.setattr(bridge_module, "to_windows_path", fake_to_windows)
    payload = {
        "path": "/tmp/shot.png",
        "output": "/tmp/out.txt",
        "save_as": "/tmp/book.xlsx",
        "other": "/tmp/untouched",
        "title": "/tmp/not-a-path-key",
    }

    converted = convert_payload_paths(payload)

    assert converted["path"] == "C:\\converted\\shot.png"
    assert converted["output"] == "C:\\converted\\out.txt"
    assert converted["save_as"] == "C:\\converted\\book.xlsx"
    assert converted["other"] == "/tmp/untouched"
    assert converted["title"] == "/tmp/not-a-path-key"
    assert seen == ["/tmp/shot.png", "/tmp/out.txt", "/tmp/book.xlsx"]
    assert payload["path"] == "/tmp/shot.png"


def test_payload_path_conversion_skips_windows_paths():
    payload = {"path": "C:\\temp\\shot.png", "output": "\\\\server\\share\\x.txt"}

    assert convert_payload_paths(payload) == payload


def test_should_convert_path(tmp_path):
    existing = tmp_path / "shot.png"
    existing.write_text("")

    assert should_convert_path("/tmp/shot.png") is True
    assert should_convert_path(str(existing)) is True
    assert should_convert_path("C:\\temp\\shot.png") is False
    assert should_convert_path("\\\\server\\share\\x.png") is False
    assert should_convert_path("") is False


def test_to_windows_path(monkeypatch):
    monkeypatch.setattr(bridge_module.shutil, "which", lambda name: "/usr/bin/wslpath")
    monkeypatch.setattr(
        bridge_module.subprocess,
        "check_output",
        lambda command, **kwargs: "C:\\temp\\shot.png\n",
    )

    assert to_windows_path("/tmp/shot.png") == "C:\\temp\\shot.png"


def test_to_windows_path_falls_back(monkeypatch):
    monkeypatch.setattr(bridge_module.shutil, "which", lambda name: None)

    assert to_windows_path("/tmp/shot.png") == "/tmp/shot.png"


def test_parse_last_json_object_ignores_noise():
    text = 'warning: hi\n{"ok": true}\n{"ok": false, "error": {"message": "x"}} trailing'

    assert parse_last_json_object(text) == {"ok": False, "error": {"message": "x"}}
    assert parse_last_json_object("no objects here") is None
    assert parse_last_json_object("") is None


def test_resolve_powershell_precedence(monkeypatch):
    monkeypatch.setenv("APP_HARNESS_POWERSHELL", "C:\\PowerShell.exe")
    monkeypatch.setattr(bridge_module.shutil, "which", lambda name: "/usr/bin/pwsh")

    assert resolve_powershell("explicit.exe") == "explicit.exe"
    assert resolve_powershell() == "C:\\PowerShell.exe"


def test_resolve_powershell_falls_back_to_path(monkeypatch):
    monkeypatch.delenv("APP_HARNESS_POWERSHELL", raising=False)
    monkeypatch.setattr(bridge_module.shutil, "which", lambda name: f"/usr/bin/{name}")

    assert resolve_powershell() == "/usr/bin/powershell.exe"


def test_resolve_powershell_uses_pwsh(monkeypatch):
    monkeypatch.delenv("APP_HARNESS_POWERSHELL", raising=False)
    monkeypatch.setattr(
        bridge_module.shutil,
        "which",
        lambda name: "/usr/bin/pwsh" if name == "pwsh" else None,
    )

    assert resolve_powershell() == "/usr/bin/pwsh"


def test_resolve_powershell_returns_default(monkeypatch):
    monkeypatch.delenv("APP_HARNESS_POWERSHELL", raising=False)
    monkeypatch.setattr(bridge_module.shutil, "which", lambda name: None)

    assert resolve_powershell() == "powershell.exe"


def test_resolve_script_precedence(monkeypatch, tmp_path):
    env_script = tmp_path / "env.ps1"
    monkeypatch.setenv("APP_HARNESS_PS1", str(env_script))

    assert resolve_script("explicit.ps1") == "explicit.ps1"
    assert resolve_script() == str(env_script)


def test_resolve_script_default(monkeypatch):
    monkeypatch.delenv("APP_HARNESS_PS1", raising=False)

    script = resolve_script()

    assert script.endswith("powershell/AppHarness.ps1")


def test_build_command_converts_existing_script(monkeypatch, tmp_path):
    script = tmp_path / "AppHarness.ps1"
    script.write_text("")
    monkeypatch.setattr(bridge_module, "to_windows_path", lambda path: "C:\\AppHarness.ps1")

    command = build_command("powershell.exe", str(script), "snapshot", {"handle": "1"})

    assert command[5] == "C:\\AppHarness.ps1"
    assert json.loads(command[9]) == {"handle": "1"}


def test_list_windows_models(monkeypatch, fake_bridge):
    def fake_run(action, payload=None):
        assert action == "list_windows"
        return {
            "windows": [
                {"handle": 42, "process_id": "17", "process_name": "EXCEL.EXE", "title": "Book1"},
                {"title": "bare"},
            ]
        }

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    windows = fake_bridge.list_windows()

    assert windows[0].handle == "42"
    assert windows[0].process_id == 17
    assert windows[0].bounds is None
    assert windows[1].handle == ""
    assert windows[1].title == "bare"


def test_snapshot_models_tolerate_missing_fields(monkeypatch, fake_bridge):
    def fake_run(action, payload=None):
        assert action == "snapshot"
        return {
            "window": {"handle": 7, "title": "Book1"},
            "elements": [
                {"control_type": "Button", "name": "Save", "depth": 1, "patterns": None},
                {},
            ],
        }

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    snapshot = fake_bridge.snapshot()

    assert snapshot.window is not None
    assert snapshot.window.handle == "7"
    assert snapshot.window.bounds is None
    assert snapshot.elements[0].runtime_id is None
    assert snapshot.elements[0].patterns == []
    assert snapshot.elements[1].control_type is None
    assert snapshot.element_count == 2
    assert snapshot.truncated is False


def test_snapshot_payload(monkeypatch, fake_bridge):
    captured = {}

    def fake_run(action, payload=None):
        captured["action"] = action
        captured["payload"] = payload
        return {"window": {"handle": "1"}, "elements": []}

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    fake_bridge.snapshot(
        handle=42,
        title="Book1",
        process="EXCEL.EXE",
        max_depth=3,
        max_elements=10,
        include_offscreen=True,
    )

    assert captured["action"] == "snapshot"
    assert captured["payload"] == {
        "handle": "42",
        "title": "Book1",
        "process_name": "EXCEL.EXE",
        "max_depth": 3,
        "max_elements": 10,
        "include_offscreen": True,
    }


def test_element_payload_omits_none(monkeypatch, fake_bridge):
    captured = {}

    def fake_run(action, payload=None):
        captured["action"] = action
        captured["payload"] = payload
        return {"invoked": True}

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    fake_bridge.invoke(handle=1, name="Save", control_type="Button")

    assert captured["action"] == "invoke"
    assert captured["payload"] == {
        "handle": "1",
        "name": "Save",
        "control_type": "Button",
        "pattern": "Invoke",
    }


def test_excel_write_payload(monkeypatch, fake_bridge):
    captured = {}

    def fake_run(action, payload=None):
        captured["action"] = action
        captured["payload"] = payload
        return {"written": True}

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    fake_bridge.excel_write(workbook="book.xlsx", sheet="Sheet1", range_="A1:B2", values=[[1, 2]])

    assert captured["action"] == "excel_write"
    assert captured["payload"] == {
        "workbook": "book.xlsx",
        "sheet": "Sheet1",
        "range": "A1:B2",
        "values": [[1, 2]],
    }


def test_excel_close_includes_save(monkeypatch, fake_bridge):
    captured = {}

    def fake_run(action, payload=None):
        captured["payload"] = payload
        return {"closed": True}

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    fake_bridge.excel_close(workbook="book.xlsx", save=False)

    assert captured["payload"] == {"workbook": "book.xlsx", "save": False}


def test_excel_close_includes_quit(monkeypatch, fake_bridge):
    captured = {}

    def fake_run(action, payload=None):
        captured["payload"] = payload
        return {"closed": True, "quit": True}

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    fake_bridge.excel_close(workbook="book.xlsx", quit=True)

    assert captured["payload"] == {"workbook": "book.xlsx", "quit": True}


def test_excel_recalculate_payload(monkeypatch, fake_bridge):
    captured = {}

    def fake_run(action, payload=None):
        captured["action"] = action
        captured["payload"] = payload
        return {"recalculated": True}

    monkeypatch.setattr(fake_bridge, "run", fake_run)
    fake_bridge.excel_recalculate(workbook="book.xlsx")

    assert captured["action"] == "excel_recalculate"
    assert captured["payload"] == {"workbook": "book.xlsx"}


def test_payload_path_conversion_accepts_pathlib(monkeypatch, tmp_path):
    path = tmp_path / "shot.png"
    path.write_text("")
    monkeypatch.setattr(bridge_module, "to_windows_path", lambda value: "C:\\shot.png")

    converted = convert_payload_paths({"path": path})

    assert converted == {"path": "C:\\shot.png"}


def completed(stdout="", stderr="", returncode=0):
    return subprocess.CompletedProcess(args=[], returncode=returncode, stdout=stdout, stderr=stderr)
