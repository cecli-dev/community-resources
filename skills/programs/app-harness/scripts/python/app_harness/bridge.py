"""Subprocess bridge for the App Harness PowerShell dispatcher.

The bridge speaks the JSON protocol described in the skill's ``references/protocol.md``.
Every call invokes PowerShell with ``-Action`` and ``-PayloadJson`` and returns the
``data`` object from the final JSON response.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Any

from app_harness.models import Snapshot, Window

PATH_PAYLOAD_KEYS = ("path", "output", "save_as")
_WINDOWS_PATH_RE = re.compile(r"^(?:[A-Za-z]:[\\/]|\\\\)")


class AppHarnessError(RuntimeError):
    """Raised when the PowerShell bridge cannot complete an action."""

    def __init__(
        self,
        action: str,
        error_type: str = "bridge_error",
        message: str = "App harness bridge call failed",
        detail: str | None = None,
        stdout: str | None = None,
        stderr: str | None = None,
        returncode: int | None = None,
    ) -> None:
        self.action = action
        self.error_type = error_type
        self.message = message
        self.detail = detail
        self.stdout = stdout
        self.stderr = stderr
        self.returncode = returncode
        super().__init__(_format_error_message(action, error_type, message, detail, stderr))


class AppHarnessBridge:
    """Run App Harness actions through the PowerShell dispatcher."""

    def __init__(
        self,
        powershell: str | None = None,
        script: str | None = None,
        timeout: float = 120.0,
        cwd: str | None = None,
    ) -> None:
        self.powershell = resolve_powershell(powershell)
        self.script = resolve_script(script)
        self.timeout = timeout
        self.cwd = cwd

    def run(self, action: str, payload: dict[str, Any] | None = None) -> dict[str, Any]:
        """Run an action and return the decoded ``data`` object."""
        converted_payload = _normalize_payload(payload or {})
        command = build_command(self.powershell, self.script, action, converted_payload)
        try:
            completed = subprocess.run(
                command,
                capture_output=True,
                text=True,
                timeout=self.timeout,
                cwd=self.cwd,
            )
        except FileNotFoundError as exc:
            raise AppHarnessError(
                action,
                "powershell_not_found",
                f"PowerShell executable not found: {self.powershell}",
            ) from exc
        except subprocess.TimeoutExpired as exc:
            raise AppHarnessError(
                action, "timeout", f"Bridge action timed out after {self.timeout} seconds"
            ) from exc
        except OSError as exc:
            raise AppHarnessError(
                action, "launch_error", f"Could not launch PowerShell: {exc}"
            ) from exc

        stdout = completed.stdout or ""
        stderr = completed.stderr or ""
        response = parse_last_json_object(stdout)

        if response is None:
            raise AppHarnessError(
                action,
                "invalid_response",
                "Bridge returned no JSON object",
                detail=stderr.strip() or None,
                stdout=stdout,
                stderr=stderr,
                returncode=completed.returncode,
            )

        if response.get("ok") is False:
            error = response.get("error")
            error_data = error if isinstance(error, dict) else {}
            raise AppHarnessError(
                action,
                error_data.get("type") or "bridge_error",
                error_data.get("message") or (str(error) if error else "Bridge action failed"),
                detail=error_data.get("detail"),
                stdout=stdout,
                stderr=stderr,
                returncode=completed.returncode,
            )

        if completed.returncode != 0:
            raise AppHarnessError(
                action,
                "bridge_error",
                f"Bridge exited with status {completed.returncode}",
                detail=stderr.strip() or None,
                stdout=stdout,
                stderr=stderr,
                returncode=completed.returncode,
            )

        data = response.get("data")
        if isinstance(data, dict):
            return data

        return {}

    def list_windows(self) -> list[Window]:
        """Return all top-level windows."""
        data = self.run("list_windows", {})
        return [Window.from_dict(item) for item in data.get("windows") or []]

    def snapshot(
        self,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        max_depth: int = 8,
        max_elements: int = 1200,
        include_offscreen: bool = False,
    ) -> Snapshot:
        """Capture a window and its UI Automation tree."""
        payload = _selector(handle, title, process)
        payload.update(
            max_depth=max_depth,
            max_elements=max_elements,
            include_offscreen=include_offscreen,
        )
        return Snapshot.from_dict(self.run("snapshot", payload))

    def screenshot(
        self,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        path: str | None = None,
        mode: str = "window",
    ) -> dict[str, Any]:
        """Save a screenshot and return its path and dimensions."""
        payload = _selector(handle, title, process)
        payload["mode"] = mode
        if path is not None:
            payload["path"] = str(path)

        return self.run("screenshot", payload)

    def invoke(
        self,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        runtime_id: str | None = None,
        automation_id: str | None = None,
        name: str | None = None,
        control_type: str | None = None,
        pattern: str = "Invoke",
    ) -> dict[str, Any]:
        """Invoke an element using the requested automation pattern."""
        payload = _element_payload(
            handle, title, process, runtime_id, automation_id, name, control_type
        )
        payload["pattern"] = pattern
        return self.run("invoke", payload)

    def set_value(
        self,
        value: Any,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        runtime_id: str | None = None,
        automation_id: str | None = None,
        name: str | None = None,
        control_type: str | None = None,
    ) -> dict[str, Any]:
        """Set an element value."""
        payload = _element_payload(
            handle, title, process, runtime_id, automation_id, name, control_type
        )
        payload["value"] = value
        return self.run("set_value", payload)

    def get_value(
        self,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        runtime_id: str | None = None,
        automation_id: str | None = None,
        name: str | None = None,
        control_type: str | None = None,
    ) -> dict[str, Any]:
        """Read an element value."""
        payload = _element_payload(
            handle, title, process, runtime_id, automation_id, name, control_type
        )
        return self.run("get_value", payload)

    def click(
        self,
        x: int,
        y: int,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        button: str = "left",
        absolute: bool = False,
    ) -> dict[str, Any]:
        """Click window-relative or absolute coordinates."""
        payload = _selector(handle, title, process)
        payload.update(x=x, y=y, button=button, absolute=absolute)
        return self.run("click", payload)

    def send_keys(
        self,
        keys: str,
        handle: str | int | None = None,
        title: str | None = None,
        process: str | None = None,
        focus: bool = True,
    ) -> dict[str, Any]:
        """Send a keystroke sequence to a window."""
        payload = _selector(handle, title, process)
        payload.update(keys=keys, focus=focus)
        return self.run("send_keys", payload)

    def excel_open(self, path: str) -> dict[str, Any]:
        """Open an Excel workbook."""
        return self.run("excel_open", {"path": str(path)})

    def excel_info(self, workbook: str | None = None, path: str | None = None) -> dict[str, Any]:
        """Return workbook metadata."""
        return self.run("excel_info", _compact(workbook=workbook, path=path))

    def excel_read(
        self,
        workbook: str | None = None,
        sheet: str | None = None,
        range_: str | None = None,
        path: str | None = None,
    ) -> dict[str, Any]:
        """Read values from a worksheet range."""
        payload = _compact(workbook=workbook, sheet=sheet, range=range_, path=path)
        return self.run("excel_read", payload)

    def excel_write(
        self,
        workbook: str | None = None,
        sheet: str | None = None,
        range_: str | None = None,
        values: Any = None,
        path: str | None = None,
    ) -> dict[str, Any]:
        """Write a two-dimensional value array to a worksheet range."""
        payload = _compact(workbook=workbook, sheet=sheet, range=range_, values=values, path=path)
        return self.run("excel_write", payload)

    def excel_save(self, workbook: str | None = None, path: str | None = None) -> dict[str, Any]:
        """Save a workbook, optionally to a new path."""
        return self.run("excel_save", _compact(workbook=workbook, path=path))

    def excel_close(
        self,
        workbook: str | None = None,
        path: str | None = None,
        save: bool | None = None,
        quit: bool | None = None,
    ) -> dict[str, Any]:
        """Close a workbook."""
        return self.run("excel_close", _compact(workbook=workbook, path=path, save=save, quit=quit))

    def excel_recalculate(
        self, workbook: str | None = None, path: str | None = None
    ) -> dict[str, Any]:
        """Recalculate a workbook."""
        return self.run("excel_recalculate", _compact(workbook=workbook, path=path))


def resolve_powershell(explicit: str | None = None) -> str:
    """Resolve the PowerShell executable from an argument, env var, or PATH."""
    if explicit:
        return explicit

    configured = os.environ.get("APP_HARNESS_POWERSHELL")
    if configured:
        return configured

    for candidate in ("powershell.exe", "pwsh"):
        resolved = shutil.which(candidate)
        if resolved:
            return resolved

    return "powershell.exe"


def resolve_script(explicit: str | None = None) -> str:
    """Resolve the PowerShell dispatcher script."""
    if explicit:
        return str(Path(explicit).expanduser())

    configured = os.environ.get("APP_HARNESS_PS1")
    if configured:
        return str(Path(configured).expanduser())

    return str(Path(__file__).resolve().parents[2] / "powershell" / "AppHarness.ps1")


def build_command(powershell: str, script: str, action: str, payload: dict[str, Any]) -> list[str]:
    """Build the PowerShell argument vector for one bridge call."""
    script_arg = to_windows_path(script) if should_convert_path(script) else script
    return [
        powershell,
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        script_arg,
        "-Action",
        action,
        "-PayloadJson",
        json.dumps(payload, ensure_ascii=False),
    ]


def convert_payload_paths(payload: dict[str, Any]) -> dict[str, Any]:
    """Return a copy of the payload with WSL paths translated for PowerShell."""
    converted = dict(payload)
    for key in PATH_PAYLOAD_KEYS:
        value = converted.get(key)
        if isinstance(value, os.PathLike):
            value = str(value)
            converted[key] = value

        if isinstance(value, str) and should_convert_path(value):
            converted[key] = to_windows_path(value)

    return converted


def should_convert_path(value: str) -> bool:
    """Return True for non-Windows paths that exist or begin with a slash."""
    if not value or _WINDOWS_PATH_RE.match(value):
        return False

    return value.startswith("/") or os.path.exists(value)


def to_windows_path(path: str) -> str:
    """Translate a WSL path with ``wslpath -w``, falling back to the input."""
    if not path or os.name == "nt":
        return path

    wslpath = shutil.which("wslpath")
    if not wslpath:
        return path

    try:
        output = subprocess.check_output(
            [wslpath, "-w", path],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return path

    converted = output.strip()
    return converted or path


def parse_last_json_object(text: str) -> dict[str, Any] | None:
    """Return the last top-level JSON object in text, ignoring extra output."""
    if not text:
        return None

    decoder = json.JSONDecoder()
    last_object = None
    index = 0
    while index < len(text):
        start = text.find("{", index)
        if start < 0:
            break

        try:
            value, end = decoder.raw_decode(text, start)
        except json.JSONDecodeError:
            index = start + 1
            continue

        if isinstance(value, dict):
            last_object = value

        index = end

    return last_object


def _compact(**values: Any) -> dict[str, Any]:
    return {key: value for key, value in values.items() if value is not None}


def _normalize_payload(payload: dict[str, Any]) -> dict[str, Any]:
    normalized = convert_payload_paths(payload)
    if normalized.get("handle") is not None:
        normalized["handle"] = str(normalized["handle"])

    return normalized


def _element_payload(
    handle: str | int | None,
    title: str | None,
    process: str | None,
    runtime_id: str | None,
    automation_id: str | None,
    name: str | None,
    control_type: str | None,
) -> dict[str, Any]:
    payload = _selector(handle, title, process)
    payload.update(
        _compact(
            runtime_id=runtime_id,
            automation_id=automation_id,
            name=name,
            control_type=control_type,
        )
    )
    return payload


def _format_error_message(
    action: str,
    error_type: str,
    message: str,
    detail: str | None,
    stderr: str | None,
) -> str:
    context = f"action={action}, type={error_type}" if action else f"type={error_type}"
    text = f"App harness bridge error ({context}): {message}"
    detail_text = detail or (stderr.strip() if stderr and stderr.strip() else None)
    if detail_text:
        text = f"{text}: {detail_text}"

    return text


def _selector(handle: str | int | None, title: str | None, process: str | None) -> dict[str, Any]:
    payload: dict[str, Any] = {}
    if handle is not None:
        payload["handle"] = str(handle)

    if title is not None:
        payload["title"] = title

    if process is not None:
        payload["process_name"] = process

    return payload
