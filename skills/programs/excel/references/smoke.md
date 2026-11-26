# Excel smoke test

This example drives desktop Excel through the App Harness protocol and checks its
work with a read-back. It is a draft integration test, not a production workflow.

The script:

1. Calls `excel_open` on the workbook path you pass.
2. Calls `excel_info` and prints the workbook sheets and active sheet.
3. Calls `excel_read` for `Dashboard!A1:B5` and prints the rows.
4. Calls `excel_write` to put a unique marker in a scratch cell.
5. Calls `excel_save` to save a temporary copy.
6. Calls `excel_close` on the save-as workbook without saving, then reopens the copy.
7. Calls `excel_read` on the scratch cell and prints `PASS` or `FAIL`.
8. Calls `excel_close` with `quit: true` in the cleanup block so Excel stops.

The original workbook is not saved by this script. The save-as copy is left in the
Windows temp directory so you can inspect it. Save-as renames the open workbook, so
the script closes it by the temp path, not by the original workbook name.

## Prerequisites

- Windows 10 or 11 with desktop Excel installed and signed in.
- An interactive desktop session. A locked or disconnected session will fail.
- Windows PowerShell 5.1 or newer.
- WSL interop enabled when running from WSL.
- A workbook with a sheet named `Dashboard`. The `A1:B5` range may be empty.
- The App Harness dispatcher (`AppHarness.ps1`) from the separate `app-harness`
  skill. Set `APP_HARNESS_PS1` to its Windows path, or pass `-DispatcherPath`.
  The script does not assume where App Harness is installed.
- The Excel adapter is included in this skill at `./scripts/powershell`; the
  script sets `APP_HARNESS_ADAPTERS` to that directory automatically.

Use a disposable copy of the workbook. The test writes a scratch cell in the open
workbook before saving the copy. Even though the original is closed without saving,
Excel dialogs, macros, or an adapter bug can still surprise you.

## Run on native Windows

The script is a Windows PowerShell script and needs a Windows path to the
workbook:

```powershell
$ExcelSkillDir = if ($env:EXCEL_SKILL_DIR) { $env:EXCEL_SKILL_DIR } else { (Get-Location).Path }

powershell -NoProfile -ExecutionPolicy Bypass `
  -File "$ExcelSkillDir\scripts\excel_smoke.ps1" `
  -WorkbookPath 'C:\work\book.xlsx'
```

## Run from WSL

The script is a Windows PowerShell script, so paths passed to it must be Windows
paths. Convert the workbook and script paths with `wslpath -w`:

```bash
cd "$EXCEL_SKILL_DIR"

WB_WIN="$(wslpath -w '/mnt/c/work/book.xlsx')"
SCRIPT_WIN="$(wslpath -w ./scripts/excel_smoke.ps1)"

powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File "$SCRIPT_WIN" \
  -WorkbookPath "$WB_WIN"
```

`$EXCEL_SKILL_DIR` is this skill's directory. If the skill directory is on the
WSL filesystem, `wslpath -w` returns a `\\wsl.localhost\...` UNC path. If your
execution policy or security software blocks scripts from UNC paths, copy the
skill directory to a Windows drive and run it there.

## Expected output

The sheet contents depend on your workbook. A passing run looks like this:

```text
opened: book.xlsx
sheets: Dashboard, Sheet1
active sheet: Dashboard
Dashboard!A1:B5:
  Name	Value
  Alpha	10
  Beta	20
wrote Dashboard!Z1
saved copy: C:\Users\you\AppData\Local\Temp\app_harness_excel_smoke_20261114_120000_ab12cd34.xlsx
PASS: wrote APP_HARNESS_SMOKE_20261114_120000 to Dashboard!Z1 and read it back from C:\Users\you\AppData\Local\Temp\app_harness_excel_smoke_20261114_120000_ab12cd34.xlsx
```

Exit code `0` means the read-back matched the marker. Exit code `1` means the
test failed; the `FAIL:` line contains the error. A `WARN:` line means cleanup
failed after the result was decided, usually because Excel still had a dialog open.

## Optional parameters

```powershell
-DashboardSheet 'Dashboard'
-ScratchCell 'Z1'
-DispatcherPath 'C:\path\to\AppHarness.ps1'
```

Use `-DispatcherPath` when `APP_HARNESS_PS1` is unset. Substitute the location of
`AppHarness.ps1`; this skill does not assume where App Harness is installed.

## What each call proves

- `excel_open` proves the dispatcher can reach Excel and open the path.
- `excel_info` proves workbook metadata is readable from the COM adapter.
- `excel_read` proves range reads return a two-dimensional value array.
- `excel_write` proves a range write accepts a two-dimensional value array.
- `excel_save` with `path` proves save-as works to a new file.
- `excel_close` with `save: false` proves the save-as workbook can be closed without
  an extra save prompt. Save-as changes the open workbook's name, so the script
  targets the temp path.
- The final `excel_read` from the reopened copy proves the write reached disk and
  is visible through a fresh application handle.

That last step is the important one. An action returning success is not evidence
that the bytes reached the file. Reading the copy back is L2 verification in the
terms used in the separate `app-harness` skill's architecture reference.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `dispatcher not found` | Pass `-DispatcherPath` with the Windows path to `AppHarness.ps1` |
| `workbook not found` | Convert the path with `wslpath -w`; check spaces and quoting |
| Script cannot be loaded or is not signed | Use `-ExecutionPolicy Bypass`; move the skill off a blocked UNC path |
| Excel opens in Protected View | Unblock the file or move it to a trusted location |
| `excel_* failed: ...` with a COM error | Close Excel dialogs, make sure no workbook is in edit mode, retry |
| `excel_save did not create ...` | Check that the adapter supports a save-as `path`; inspect the dispatcher error envelope |
| `returned invalid JSON` | Run with `-NoProfile`; check for warnings printed before the JSON |
| Test hangs | Excel may be showing a modal dialog; close it, then rerun |

If the workbook has macros or external links, run the smoke test against a clean
copy rather than the file you care about.

## Relation to the protocol

The script only uses protocol actions: `excel_open`, `excel_info`, `excel_read`,
`excel_write`, `excel_save`, and `excel_close`. It does not call COM directly and
does not read Excel through the UIA tree. The dispatcher owns that choice.

The save-as payload uses `{"workbook": "...", "path": "..."}`. Save-as behavior is
a draft detail; see [com-reference.md](./com-reference.md) and confirm it against
the Excel adapter implemented by the separate `app-harness` skill.
