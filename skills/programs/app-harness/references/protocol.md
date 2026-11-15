# App Harness wire protocol (draft)

All bridge calls are one JSON object in and one JSON object out.

```text
powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File scripts/powershell/AppHarness.ps1 \
  -Action <action> -PayloadJson '<json>'
```

Success:

```json
{"ok": true, "action": "snapshot", "data": {}}
```

Failure:

```json
{"ok": false, "action": "snapshot", "error": {"type": "...", "message": "...", "detail": "..."}}
```

Handles are decimal process window handles encoded as strings so JavaScript and
PowerShell round-trip them safely.

## Common objects

### Window

```json
{
  "handle": "123456",
  "process_id": 4242,
  "process_name": "EXCEL.EXE",
  "title": "Book1 - Excel",
  "class_name": "XLMAIN",
  "bounds": {"left": 0, "top": 0, "width": 1280, "height": 900},
  "foreground": true,
  "enabled": true
}
```

### Element

```json
{
  "id": "e12",
  "runtime_id": "42.1234.1",
  "parent_id": "e4",
  "depth": 3,
  "index": 0,
  "control_type": "Button",
  "name": "Save",
  "automation_id": "SaveButton",
  "class_name": "Button",
  "value": null,
  "enabled": true,
  "offscreen": false,
  "bounds": {"left": 10, "top": 20, "width": 80, "height": 24},
  "patterns": ["Invoke", "LegacyIAccessible"]
}
```

## Actions

### `list_windows`

Payload: `{}`

Data: `{"windows": [Window, ...]}`

### `snapshot`

Payload:

```json
{"handle": "123456", "max_depth": 8, "max_elements": 1200, "include_offscreen": false}
```

`handle` is optional when `title` is supplied. Data:

```json
{"window": Window, "elements": [Element, ...], "truncated": false, "element_count": 512}
```

### `screenshot`

Payload:

```json
{"handle": "123456", "path": "C:\\temp\\shot.png", "mode": "window"}
```

`mode` is `window` (default) or `screen`. Data:

```json
{"path": "C:\\temp\\shot.png", "width": 1280, "height": 900}
```

### `invoke`

Payload selects by `runtime_id`, `automation_id`, or `name` + `control_type`:

```json
{"handle": "123456", "runtime_id": "42.1234.1", "pattern": "Invoke"}
```

Data: `{"invoked": true, "element": Element}`

### `set_value` / `get_value`

```json
{"handle": "123456", "runtime_id": "42.1234.1", "value": "Sheet1!A1"}
```

`get_value` data: `{"value": "...", "element": Element}`

### `click`

Coordinates are window-relative unless `absolute` is true:

```json
{"handle": "123456", "x": 120, "y": 48, "button": "left", "absolute": false}
```

Data: `{"clicked": true, "screen": {"x": 120, "y": 48}}`

### `send_keys`

```json
{"handle": "123456", "keys": "^s", "focus": true}
```

Data: `{"sent": true}`

### Excel actions

All Excel actions use the signature: `excel_open`, `excel_attach`, `excel_info`,
`excel_read`, `excel_write`, `excel_save`, `excel_close`.

```json
{"path": "C:\\work\\book.xlsx"}
{"workbook": "book.xlsx", "sheet": "Sheet1", "range": "A1:C3"}
{"workbook": "book.xlsx", "sheet": "Sheet1", "range": "A1:C3", "values": [[1, 2, 3], [4, 5, 6]]}
{"workbook": "book.xlsx", "save": false, "quit": true}
```

`excel_info` data:

```json
{"workbook": "book.xlsx", "path": "C:\\work\\book.xlsx", "sheets": ["Sheet1"], "active_sheet": "Sheet1", "charts": 0}
```

`excel_read` data: `{"values": [[...]], "rows": 3, "columns": 3}`

`excel_close` data: `{"closed": true, "quit": true}`. `quit` defaults to false;
when true the adapter closes the resolved workbook and then quits Excel.

## Handle resolution

Every window action accepts either `handle`, or a `title` substring plus optional
`process_name`. The bridge resolves the handle on each call. This keeps the CLI
stateless while a persistent daemon can later cache sessions.
