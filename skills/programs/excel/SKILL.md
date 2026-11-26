---
name: excel
description: "Drive desktop Microsoft Excel through the App Harness COM adapter: open workbooks, read and write ranges, recalculate, save or SaveAs, and close. Use when formulas, calculation, charts, pivots, or Excel dialogs matter, or an .xlsx must be exercised in the real Excel GUI. Not for data-only transforms (openpyxl is cheaper) and not for generating .xlsx files (use the files/xlsx skill)."
allowed-tools: Bash(python3 -m app_harness:*), Bash(python -m app_harness:*), Bash(app-harness:*), Bash(powershell.exe:*), Bash(powershell:*), Bash(wslpath:*), Bash(taskkill.exe:*), Bash(cd:*)
---

# Excel (App Harness COM adapter)

Excel-specific automation built on the experimental App Harness bridge. Range
reads, range writes, workbook metadata, recalculation, save, and close go
through Excel's COM object model rather than cell-by-cell UIA traversal. One
JSON object in, one JSON object out; every call starts a fresh PowerShell
process and re-attaches to Excel.

This skill owns the Excel commands and semantics. The dispatcher, COM adapter,
and generic window/UIA guidance live in the separate `app-harness` skill. Read
that skill for the bridge contract, timeouts, and window-level actions.

| File | Contents |
|---|---|
| `./references/com-reference.md` | Excel wire actions, payloads, adapter behavior, raw-protocol fields |
| `./references/smoke.md` | End-to-end smoke-test walkthrough and expected output |
| `./scripts/excel_smoke.ps1` | Runnable open / read / write / SaveAs / reopen test |

## When to use it

| Task | Use |
|---|---|
| Formulas, calculation, charts, pivots, Excel dialogs, real rendering | This skill (`excel_*` actions) |
| Read or transform an `.xlsx` where formulas and rendering do not matter | A file library such as `openpyxl`, or the `files/xlsx` skill |
| Build a new `.xlsx` from data | The `files/xlsx` skill, not a live Excel instance |
| Drive Excel's menus, ribbon, or a modal Office dialog | App Harness UIA from `app-harness`, then `excel_*` for range work |
| Excel is not installed, or there is no Windows host | Not possible; the COM adapter needs desktop Excel on Windows |

Use Excel COM when the file alone cannot answer the question: a formula's
computed value, a pivot/chart result, a calculation mode, or a SaveAs that must
match Excel's own output. For bulk data extraction, a file library is cheaper
and does not need a live desktop.

## Prerequisites and layout

- Windows 10/11 with desktop Microsoft Excel installed and signed in.
- An **interactive, unlocked** desktop session. A locked, disconnected, or
  RDP-suspended session breaks COM, UIA, and screenshots.
- Windows PowerShell 5.1 or newer (`powershell.exe`); `pwsh` also works.
- The generic App Harness dispatcher (`AppHarness.ps1`) and Python CLI from
  the separate `app-harness` skill. This skill includes its own
  `scripts/powershell/ExcelAdapter.psm1`.
- Python 3 on the machine that runs the CLI. From WSL that is the Linux Python;
  on native Windows it is Windows Python.

Set `EXCEL_SKILL_DIR` once per shell and point App Harness at this skill's
adapter directory. The adapter directory must be a Windows path because the
dispatcher runs under Windows PowerShell.

```bash
# WSL
cd /path/to/excel-skill
export EXCEL_SKILL_DIR="${EXCEL_SKILL_DIR:-$PWD}"
export APP_HARNESS_ADAPTERS="$(wslpath -w "$EXCEL_SKILL_DIR/scripts/powershell")"
export WSLENV="${WSLENV:+$WSLENV:}APP_HARNESS_ADAPTERS"
```

```powershell
# Windows PowerShell
$ExcelSkillDir = if ($env:EXCEL_SKILL_DIR) { $env:EXCEL_SKILL_DIR } else { (Get-Location).Path }
$env:APP_HARNESS_ADAPTERS = Join-Path $ExcelSkillDir 'scripts\powershell'
```

The CLI is available as `app-harness`. If the console script is not on `PATH`,
install the App Harness Python package or run its module with `python -m app_harness`
(Windows) / `python3 -m app_harness` (WSL). This skill does not assume where the
App Harness skill is installed.

## Running on Windows vs from WSL

The CLI is pure Python and the bridge always runs the PowerShell dispatcher on
the Windows host. The differences are which interpreter you use, how paths are
written, and how PowerShell is launched.

### Native Windows

```powershell
app-harness run --action excel_info --payload-json '{"workbook":"book.xlsx"}'
# or, if the console script is not on PATH:
python -m app_harness run --action excel_info --payload-json '{"workbook":"book.xlsx"}'
```

- Use Windows Python (`python`, or `py -3` if that launcher exists).
- Pass Windows paths directly: `C:\work\book.xlsx`. Quoting with single quotes
  handles spaces; no `wslpath` step is needed.
- The client resolves `powershell.exe` from PATH, then `pwsh`. If neither is
  found, set `APP_HARNESS_POWERSHELL` to the full executable path.
- `APP_HARNESS_PS1` is optional because the default dispatcher path is resolved
  relative to the Python package. Set it when the scripts were copied elsewhere.
- Drive letters, UNC paths, and mapped network drives behave as in any Windows
  process. Prefer a local path over a UNC path for Excel files.

### From WSL (interop)

```bash
app-harness run --action excel_info --payload-json '{"workbook":"book.xlsx"}'
# or:
python3 -m app_harness run --action excel_info --payload-json '{"workbook":"book.xlsx"}'
```

- WSL interop must be enabled. `powershell.exe` on `PATH` is the entry point;
  test with
  `powershell.exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'`.
- The CLI translates `path`, `output`, and `save_as` payload values with
  `wslpath -w`: `/mnt/c/work/book.xlsx` becomes `C:\work\book.xlsx`, and other
  absolute Linux paths become `\\wsl.localhost\<distro>\...`.
- `--payload-file` is read by the Linux-side CLI, so keep that argument a
  Linux path. Only the decoded JSON payload is sent across.
- The adapter also accepts `/mnt/<drive>/...` and other `/`-rooted paths and
  translates them host-side, but letting the client translate first is less
  surprising.
- Scripts launched through a `\\wsl.localhost` UNC path can be blocked by
  execution policy or security software. If that happens, copy the skill
  checkout to a Windows drive and point `APP_HARNESS_PS1` at the copy.
- Excel and its windows live on the Windows desktop. WSLg/Linux GUI apps are not
  addressable through this bridge.

| Concern | Native Windows | From WSL |
|---|---|---|
| Python | `python` (Windows Python) | `python3` (Linux Python) |
| PowerShell | `powershell.exe` / `pwsh` on PATH | `powershell.exe` via interop |
| Workbook path | `C:\work\book.xlsx` | `/mnt/c/work/book.xlsx` (auto-translated) |
| `wslpath` | Not used | Used by the client for `path`/`output`/`save_as` |
| Script location | Local Windows path | `\\wsl.localhost\...` UNC by default |
| Extra setup | None | WSL interop enabled |

## Command surface

App Harness exposes a generic `run` command. This skill supplies the action
names, payload fields, and adapter:

```bash
python3 -m app_harness run --action excel_open --payload-json '{"path":"/mnt/c/work/book.xlsx"}'
python3 -m app_harness run --action excel_info --payload-json '{"workbook":"book.xlsx"}'
python3 -m app_harness run --action excel_read --payload-json '{"workbook":"book.xlsx","sheet":"Sheet1","range":"A1:C3"}'
python3 -m app_harness run --action excel_write --payload-json '{"workbook":"book.xlsx","sheet":"Sheet1","range":"A1:C3","values":[[1,2,3],[4,5,6]]}'
python3 -m app_harness run --action excel_save --payload-json '{"workbook":"book.xlsx"}'
python3 -m app_harness run --action excel_save --payload-json '{"workbook":"book.xlsx","path":"/mnt/c/work/copy.xlsx"}'
python3 -m app_harness run --action excel_close --payload-json '{"workbook":"book.xlsx"}'
python3 -m app_harness run --action excel_close --payload-json '{"workbook":"book.xlsx","save":true}'
python3 -m app_harness run --action excel_close --payload-json '{"quit":true}'
```

`--payload-json` takes one JSON object. Use `--payload-file <path>` for larger
payloads. `--json` is accepted before or after `run`; without it, `run` prints
formatted JSON too. `open` is the only action that may create an Excel
instance; every other action needs Excel already running.

| Action | Required payload | Optional payload | Returns |
|---|---|---|---|
| `excel_open` | `path` | `read_only` | workbook, path, sheets, active_sheet, charts |
| `excel_info` | none (`workbook` recommended) | `path` | sheets, active_sheet, charts |
| `excel_read` | `range` (`workbook` recommended) | `sheet`, `path` | 2D `values`, rows, columns, sheet, range, `formula` |
| `excel_write` | `range`, `values` (`workbook` recommended) | `sheet`, `path` | written, rows, columns, sheet, range |
| `excel_save` | none (`workbook` recommended) | `path` (SaveAs) | saved, workbook, path |
| `excel_close` | none (`workbook` recommended) | `save`, `quit` | closed, quit |

## Addressing rules

- **Workbook**: a name (`book.xlsx`) or full path (`C:\work\book.xlsx` or
  `/mnt/c/work/book.xlsx`), matched case-insensitively against open workbooks.
  With no `workbook` field, the active workbook is used, else the first open one.
- **Sheet**: name (case-insensitive) or a 1-based index string (`1`). With no
  `sheet` field, the active sheet is used.
- **Range**: A1 notation, for example `A1:C3` or `Z1`. `read` and `write` both
  require a range; there is no whole-sheet shorthand.
- **After SaveAs**, the open workbook is renamed to the new path. Later calls
  must target the new name/path; the original file on disk is unchanged.

## Recipes

### Read computed values

```bash
python3 -m app_harness run --action excel_read --payload-json '{"workbook":"book.xlsx","sheet":"Dashboard","range":"A1:B5"}'
```

`values` is always two-dimensional (`[[...]]` even for one cell) and comes from
`Range.Value2`. You get computed values, not formula text; empty cells are
`null`. Use the boolean `formula` field to learn whether the range contains a
formula, but not which one. To inspect formula text, read the file with a file
library instead.

### Write a block of values

```bash
python3 -m app_harness run --action excel_write --payload-json '{"workbook":"book.xlsx","sheet":"Data","range":"A1:C2","values":[["Alpha",10,true],["Beta",20,false]]}'
```

- The array must fill the range **exactly**: `rows * columns` must equal the
  range cell count, or the adapter throws
  `values shape RxC does not match range ...`.
- A 1D array is treated as one row. For a single cell, pass `[[value]]`.
- Writes go through `Value2`, so pass literal values (numbers, strings,
  booleans, dates as Excel serials if you need exactness), not formula strings.
  To enter a formula, type it through `app-harness keys` or set it with a COM
  script; the adapter has no formula-write action.
- For larger payloads, write the whole JSON object to a Linux-side file and
  pass `--payload-file /path/payload.json` (read locally in WSL).

### Read back and verify

Always read the range back after a write, and read the file back through a
fresh open after a save when the bytes matter. A success envelope only means the
COM call returned.

```bash
python3 -m app_harness run --action excel_write --payload-json '{"workbook":"book.xlsx","sheet":"Data","range":"Z1","values":[["marker"]]}'
python3 -m app_harness run --action excel_read --payload-json '{"workbook":"book.xlsx","sheet":"Data","range":"Z1"}'
python3 -m app_harness run --action excel_save --payload-json '{"workbook":"book.xlsx","path":"/mnt/c/work/copy.xlsx"}'
python3 -m app_harness run --action excel_close --payload-json '{"workbook":"book.xlsx","path":"/mnt/c/work/copy.xlsx"}'
python3 -m app_harness run --action excel_open --payload-json '{"path":"/mnt/c/work/copy.xlsx"}'
python3 -m app_harness run --action excel_read --payload-json '{"workbook":"copy.xlsx","sheet":"Data","range":"Z1"}'
```

The full sequence, including cleanup, is in `./references/smoke.md` and
`./scripts/excel_smoke.ps1`.

### Save a copy

```bash
python3 -m app_harness run --action excel_save --payload-json '{"workbook":"book.xlsx","path":"/mnt/c/work/copy.xlsx"}'
```

`SaveAs(..., 51)` forces `.xlsx`. The directory must already exist; the adapter
will not create it. Do not use this to produce `.csv`, `.xls`, or macro-enabled
workbooks. The original workbook on disk is unchanged, but the live workbook is
renamed, so close or address it by the new path.

### Close and quit safely

- `excel_close` defaults `save` to false, so unsaved edits are discarded.
- Set `save: true` in the payload to save first, then close.
- Set `quit: true` to quit the Excel application. With `save: true`, the adapter first saves
  **every** open workbook; with `DisplayAlerts` off, other unsaved workbooks can
  be lost. Treat `excel_close` with `quit: true` as destructive to every workbook in that Excel
  instance.
- A close against a non-running Excel returns `{"closed": false, "quit": false}`
  without an error.

## Semantics that matter

- **Excel must be running** for every action except `open`. `Excel is not
  running.` means open a workbook first or run the `excel_open` action.
- **Serialize calls.** Each call is a separate PowerShell process doing COM
  `GetActiveObject` / `New-Object`; overlapping Excel calls can race, block, or
  hit a modal dialog. Never run two `excel_*` commands concurrently.
- **`open` refuses a missing file**, makes Excel visible (`Visible = true`), and
  disables alert dialogs. A workbook from an untrusted or UNC location can still
  open in Protected View or read-only.
- **Macros and external links** can run on open depending on Trust Center
  settings. Work on a disposable copy.
- **`read` uses `Value2`**, so dates are serial numbers and currency/format is
  not included. Read the file with `openpyxl` if you need number formats.
- **Recalculation** uses `excel_recalculate`; `read` does not force a
  recalculation.
- **One COM instance.** The adapter attaches to the running `Excel.Application`;
  it does not isolate workbooks or create a private instance.
- **Timeout.** The Python client kills a call after 120 s
  (`AppHarnessBridge(timeout=...)`), but COM has no protocol-level timeout; a
  hung Excel can leave an action half-applied.

## Raw protocol fallback

Use the dispatcher directly when you need `excel_attach` or `excel_recalculate`
without the Python wrapper, or when the Python package is unavailable. The
dispatcher is `AppHarness.ps1`, provided by the separate `app-harness` skill. Set
`APP_HARNESS_PS1` to its Windows path and keep `APP_HARNESS_ADAPTERS` pointed at
this skill's `scripts/powershell` directory, or substitute those paths in the
examples.

From WSL:

```bash
HARNESS="${APP_HARNESS_PS1:?set APP_HARNESS_PS1 to AppHarness.ps1}"
powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File "$HARNESS" -Action excel_recalculate -PayloadJson '{"workbook":"book.xlsx"}'
```

From Windows PowerShell:

```powershell
& $env:APP_HARNESS_PS1 `
  -Action excel_recalculate -PayloadJson '{"workbook":"book.xlsx"}'
```

Raw calls do **not** translate paths; pass Windows paths yourself. Payload field
names are snake_case. See `./references/com-reference.md` for every Excel action,
response shape, and field.

## Safety

- **Destructive by default.** `save` overwrites; SaveAs renames the open
  workbook and leaves the original; `excel_close` without `save: true` discards edits;
  `excel_close` with `quit: true` can discard every unsaved workbook. Ask before doing these
  against real files, and test on copies.
- **Alerts are suppressed.** `DisplayAlerts = false` means Excel will not prompt
  about overwrites or unsaved changes; your code must make those decisions.
- **Live desktop.** `open` makes Excel visible on the signed-in desktop. Do not
  drive it while the user is working, and expect modal dialogs to block COM.
- **No sandbox or audit.** The bridge runs as the signed-in Windows user.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `Excel is not running.` | `excel_read` / `excel_info` / `excel_save` / `excel_close` and the other non-open actions need a live instance. Run `excel_open`, or open Excel manually, then retry. |
| `No workbook is open in Excel.` / `Workbook 'x' is not open in Excel.` | Pass `workbook` with the open name or full path. After SaveAs, target the new path. |
| `Workbook not found: ...` | The file does not exist or path translation/quoting failed. In WSL, convert with `wslpath -w`; single-quote paths with spaces. |
| `Worksheet 'x' was not found` | Check `excel_info` sheet names (spaces matter). A numeric string selects a 1-based index. |
| `values shape RxC does not match range ...` | The range must contain exactly `rows * columns` cells. |
| `Save directory does not exist` | Create the target Windows directory first; SaveAs does not create it. |
| `Workbook 'x' has not been saved yet; provide payload.path.` | A never-saved workbook has no `Path`. Use `excel_save` with a `path`. |
| Excel opens in Protected View / read-only | Unblock the file or move it to a trusted location; prefer a local copy over a UNC path. |
| `excel_*` fails with a COM error | Excel is busy, a modal dialog is open, or the workbook name is ambiguous. Close dialogs, target an exact path, retry on a disposable instance. |
| Call hangs or times out | A modal Excel/Office dialog or hung COM call. Dismiss it on the desktop, then retry; the client timeout is 120 s. |
| Lingering `EXCEL.EXE` | `excel_close` with `quit: true`; if it will not exit, `taskkill.exe //IM EXCEL.EXE //F` (forces exit and loses unsaved data). Check with `app-harness windows`. |
| Non-ASCII values mangled | PowerShell 5.1 / WSL interop encoding. Keep payloads ASCII where possible; pass a UTF-8 `--payload-file` for longer text. |
| `returned invalid JSON` | PowerShell warnings before the JSON, or a profile side effect. The client uses `-NoProfile`; run the raw command to see stdout/stderr. |

## Smoke test

`./scripts/excel_smoke.ps1` opens a workbook, reads `Dashboard!A1:B5`, writes a
unique marker to a scratch cell, saves a temp copy, closes and reopens the copy,
and verifies the read-back. It leaves the original untouched and puts the copy
in the Windows temp directory.

Set `APP_HARNESS_PS1` to the dispatcher's Windows path, or pass `-DispatcherPath`.
The script does not assume where App Harness is installed.

```powershell
# Windows PowerShell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$ExcelSkillDir\scripts\excel_smoke.ps1" `
  -WorkbookPath 'C:\work\book.xlsx'
```

```bash
# WSL
WB_WIN="$(wslpath -w '/mnt/c/work/book.xlsx')"
SCRIPT_WIN="$(wslpath -w "$EXCEL_SKILL_DIR/scripts/excel_smoke.ps1")"
powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File "$SCRIPT_WIN" -WorkbookPath "$WB_WIN"
```

See `./references/smoke.md` for prerequisites, expected output, and failure modes.

## Implementation location

The Excel COM adapter is included in this skill at
`./scripts/powershell/ExcelAdapter.psm1`. The generic dispatcher, Python client,
and `run` command come from the separate `app-harness` skill. Changes to Excel
actions belong here; changes to the generic bridge belong in `app-harness`.
