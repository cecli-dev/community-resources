# Excel COM reference (App Harness draft)

Low-level reference for the `excel_*` actions implemented by this skill's Excel
adapter (`./scripts/powershell/ExcelAdapter.psm1`). App Harness's generic `run`
command wraps the happy path; use this page for the raw protocol, exact payloads,
response shapes, and adapter behavior.

## Invoking the dispatcher

The dispatcher takes one action name and one JSON payload:

```text
AppHarness.ps1 -Action <action> -PayloadJson '<json>'
```

Success and failure use the standard App Harness envelope:

```json
{"ok": true, "action": "excel_read", "data": {}}
```

```json
{"ok": false, "action": "excel_read", "error": {"type": "...", "message": "...", "detail": "..."}}
```

Set `APP_HARNESS_PS1` to the dispatcher's Windows path, and set
`APP_HARNESS_ADAPTERS` to this skill's `scripts/powershell` directory (a Windows
path). To pass it into `powershell.exe` from WSL, add it to `WSLENV`:

```bash
export APP_HARNESS_ADAPTERS="$(wslpath -w ./scripts/powershell)"
export WSLENV="${WSLENV:+$WSLENV:}APP_HARNESS_ADAPTERS"
```

Pass Windows paths inside the payload because raw calls do not translate paths:

```bash
HARNESS="${APP_HARNESS_PS1:?set APP_HARNESS_PS1 to AppHarness.ps1}"
powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File "$HARNESS" -Action excel_info -PayloadJson '{"workbook":"book.xlsx"}'
```

From native Windows PowerShell:

```powershell
& $env:APP_HARNESS_PS1 `
  -Action excel_info -PayloadJson '{"workbook":"book.xlsx"}'
```

## Actions

### `excel_open`

```json
{"path": "C:\\work\\book.xlsx", "read_only": false}
```

Creates or attaches to `Excel.Application`, sets `Visible = true`, disables
alerts, and opens the path. Fails when the file does not exist. `read_only` is
optional and defaults to `false`. Responds with the workbook-info object below.
A file from an untrusted or UNC location may still open in Protected View or
read-only despite `read_only: false`.

### `excel_attach`

```json
{"workbook": "book.xlsx"}
```

Attaches to a running Excel instance, makes it visible, resolves the workbook,
and calls `Activate()`. Responds with the workbook-info object. Invoke it with
`run --action excel_attach` or the raw protocol.

### `excel_info`

```json
{"workbook": "book.xlsx"}
```

`workbook` is optional; omitting it uses the active workbook, then the first
open workbook. Responds with:

```json
{
  "workbook": "book.xlsx",
  "path": "C:\\work\\book.xlsx",
  "sheets": ["Dashboard", "Sheet1"],
  "active_sheet": "Dashboard",
  "charts": 0
}
```

`charts` counts `ChartObjects` across the workbook's worksheets.

### `excel_read`

```json
{"workbook": "book.xlsx", "sheet": "Sheet1", "range": "A1:C3"}
```

`range` is required; `sheet` is optional (active sheet by default). Responds
with:

```json
{
  "values": [["Name", "Value", null], ["Alpha", 10, null], ["Beta", 20, null]],
  "rows": 3,
  "columns": 3,
  "sheet": "Sheet1",
  "range": "A1:C3",
  "formula": false
}
```

`values` is always a two-dimensional array, even for one cell. Values are
`Range.Value2`: computed values, with `null` for empty cells. `formula` reports
whether any cell in the range has a formula; it does not return formula text.

### `excel_write`

```json
{"workbook": "book.xlsx", "sheet": "Sheet1", "range": "A1:C3", "values": [[1, 2, 3], [4, 5, 6]]}
```

`values` is required. The array is normalized to two dimensions; a one-
dimensional array becomes a single row. The number of cells must match the range
exactly, or the adapter throws
`values shape RxC does not match range '...' (N cells).` The adapter assigns
`Range.Value2`, so the values are literals, not formulas. Responds with:

```json
{"written": true, "rows": 2, "columns": 3, "sheet": "Sheet1", "range": "A1:C3"}
```

### `excel_save`

In place:

```json
{"workbook": "book.xlsx"}
```

Save-as:

```json
{"workbook": "book.xlsx", "path": "C:\\work\\copy.xlsx"}
```

- Without `path`, calls `Workbook.Save()`. A never-saved workbook has no `Path`
  and fails with `Workbook 'x' has not been saved yet; provide payload.path.`
- With `path`, validates that the parent directory exists, then calls
  `SaveAs(path, 51)`. File format `51` is `.xlsx`. Save-as renames the live
  workbook; the original file on disk is untouched.

Responds with:

```json
{"saved": true, "workbook": "copy.xlsx", "path": "C:\\work\\copy.xlsx"}
```

### `excel_close`

```json
{"workbook": "book.xlsx", "save": false, "quit": false}
```

- `save` defaults to `false`: `Workbook.Close(false)` discards unsaved edits.
- `quit` defaults to `false`: `Application.Quit()` only when true.
- With `save: true`, the adapter saves the resolved workbook before closing. If
  `quit: true` is also set, it attempts to save **every** open workbook before
  quitting, swallowing per-workbook save errors.
- Omitting `workbook` closes the active/first workbook.
- If Excel is not running, returns `{"closed": false, "quit": false}` without an
  error.

Responds with `{"closed": true, "quit": true}` on success.

### `excel_recalculate`

```json
{"workbook": "book.xlsx"}
```

Calls `Application.CalculateFullRebuild()`. `workbook` is optional and only used
to resolve/report the workbook; the calculation is application-wide. Responds
with `{"calculated": true, "workbook": "book.xlsx"}`. Invoke it with
`run --action excel_recalculate` or the raw protocol.

## Workbook, sheet, and path resolution

- **Workbook lookup** accepts a full path or a bare name (for example
  `book.xlsx`). Full names are normalized (slashes to backslashes, trailing
  slash removed) and compared case-insensitively; then names are compared
  case-insensitively. With no reference, `ActiveWorkbook`, then the first open
  workbook, is used.
- **Sheet lookup** compares worksheet names case-insensitively. A purely numeric
  string is then treated as a 1-based index. With no sheet, `ActiveSheet`, then
  the first worksheet, is used.
- **Path translation in the adapter**: `/mnt/<drive>/...` maps to
  `<DRIVE>:\...`; any other `/`-rooted path maps to
  `\\wsl.localhost\<distro>\...` using `WSL_DISTRO_NAME`, or a distro parsed
  from a `\\wsl.localhost\` current directory. If the distro is unknown, the
  adapter throws `Cannot translate Unix path ...`. Windows paths pass through.
- **The Python client** also translates `path`, `output`, and `save_as` payload
  keys with `wslpath -w`, so normal CLI use rarely exercises the adapter's own
  translation. Raw protocol calls do not get client-side translation.

## Adapter behavior and limits

- **One shared instance.** `GetActiveObject('Excel.Application')` first; only
  `excel_open` creates a new COM instance when none exists. There is no private
  or isolated Excel instance.
- **Alerts off.** Every entry point sets `DisplayAlerts = false`, so Excel will
  not prompt about overwrites or unsaved changes.
- **Visible.** `open` and `attach` set `Visible = true`.
- **Stateless calls.** Each action starts a fresh PowerShell process, imports
    the module, resolves the application and workbook again, and releases COM
objects in `finally` where applicable. Do not run Excel actions concurrently.
- **No formula write.** The adapter exposes `Value2` only. Set formulas through
  UIA/keys or a separate COM script.
- **No formats.** Number formats, styles, conditional formatting, charts, and
  pivots are not exposed by the adapter. Use UIA, a COM script, or a file library
  for those; use the adapter for range values and workbook lifecycle.
- **No events or waits.** Poll by reading back; never sleep blind and assume an
  action committed.

## Draft app profile (design note)

The architecture doc describes app profiles but does not implement them. If one
is added for Excel, the intended shape is:

```json
{
  "name": "excel",
  "match": {
    "process_names": ["EXCEL.EXE"],
    "window_classes": ["XLMAIN"]
  },
  "preferred_tiers": ["com", "uia"],
  "selectors": {
    "name_box": {"automation_id": "FormulaBar", "control_type": "Edit"},
    "save_button": {"name": "Save", "control_type": "Button"}
  },
  "verification": {
    "after_write": ["read_back_range"],
    "after_save": ["read_back_file"]
  },
  "policy": {
    "destructive_actions": ["excel_save", "excel_close"],
    "require_copy_for_save": true
  }
}
```

Profiles would recognize the app, declare preferred grounding tiers and known
selectors, declare verification recipes, and classify destructive actions for a
future approval layer. See the separate `app-harness` skill's architecture
reference.
