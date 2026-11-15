---
name: app-harness
description: "Drive native Windows desktop apps from WSL through the experimental App Harness bridge: list windows, UIA snapshots, semantic invoke/set-value, SendKeys, coordinate clicks, and Excel COM. Use for Excel and Office dialogs, Explorer, and Win32/LoB apps that have no API or file-level route. Not for web pages (use browser-harness) or plain file/API work."
allowed-tools: Bash(python3 -m app_harness:*), Bash(python3 -m pip install -e:*), Bash(app-harness:*), Bash(powershell.exe:*), Bash(wslpath:*), Bash(taskkill.exe:*), Bash(cd:*)
---

# App Harness (experimental)

Windows desktop-app automation for agents. One JSON object in, one JSON object
out; every call starts a fresh PowerShell process and resolves the window again.
No daemon, no session, no events, no waits.

Accessibility-first: the UIA control tree is the primary observation and action
surface, Excel COM handles ranges and workbook metadata, screenshots are for
inspection and last-resort grounding. This is a draft, not a supported product.

All paths below are relative to this skill's directory. `$SKILL_DIR` is the
directory containing this `SKILL.md`; set it once per shell if it is not already
defined:

```bash
export SKILL_DIR="${SKILL_DIR:-$PWD}"   # run after cd'ing into the skill directory
```

| Path | Contents |
|---|---|
| `references/protocol.md` | JSON envelope, actions, and payloads |
| `references/architecture.md` | Design boundaries and adapter layout |
| `references/research.md` | Prior art and evidence |
| `references/excel-smoke.md` | Excel read/write/save/read-back smoke test |
| `scripts/excel_smoke.ps1` | Runnable Excel smoke test |
| `scripts/python/`, `scripts/powershell/` | Python client/CLI and the PowerShell dispatcher/adapters |

## When to use it

| Task | Use |
|---|---|
| Web page, logged-in session, JS-rendered UI | `browser-harness`, not this |
| Public data over HTTP, a REST API, a file on disk | `curl`/fetch/file tools, not this |
| Read or transform an `.xlsx` where formulas/rendering don't matter | A file library (`openpyxl`) is cheaper and safer |
| Excel GUI semantics: formulas/calculation, charts, pivots, SaveAs, dialogs | App Harness `excel_*` |
| Native Windows app with no API: Office dialogs, Explorer, LoB apps | App Harness UIA |
| Things must run on Linux/macOS | Not possible; this is Windows-only |

Escalate to App Harness when the file/API/browser route cannot see or change the
thing the user cares about. Do not use it for bulk data extraction that COM or a
file library can do without a live desktop.

## Quick start

Run from this skill; the `app-harness` console script may not be on PATH:

```bash
cd "$SKILL_DIR/scripts/python"
python3 -m app_harness --help
python3 -m app_harness windows                  # handle, process, title (TAB-separated)
python3 -m app_harness --json windows           # protocol-shaped JSON
```

`--json` works before or after the subcommand. Persistent install (optional):

```bash
python3 -m pip install -e "$SKILL_DIR/scripts/python"
app-harness --help
```

Requirements: Windows 10/11 with an **interactive, signed-in, unlocked** desktop,
Windows PowerShell 5.1+, and WSL interop enabled. The client finds
`powershell.exe` on PATH; override with `APP_HARNESS_POWERSHELL` and
`APP_HARNESS_PS1`. If PowerShell cannot be launched, WSL interop is broken and no
command here will work.

`python3 -m app_harness mcp` starts an optional FastMCP stdio server (needs the
`[mcp]` extra). Use it only when an MCP client needs tools instead of a CLI.

## Preflight

Before driving a window, inspect what is actually there:

```bash
cd "$SKILL_DIR/scripts/python"
python3 -m app_harness windows
python3 -m app_harness snapshot --handle <handle> --max-depth 8 --max-elements 400
```

- `windows` success: the target appears with a decimal handle, the expected
  process name, and the expected title. Empty output means no visible titled
  windows — see Troubleshooting.
- `snapshot` success: a `window` object plus an `elements` array. A tiny array or
  bounds of `-32000` means the window is minimized or cloaked; restore it.
  `truncated: true` means your budget cut the tree.
- Excel preflight: `excel info --workbook <workbook>` returns `sheets` and
  `active_sheet`; `Excel is not running` means open the workbook first.

Treat `<handle>` and `<runtime_id>` as placeholders. Fill them from the previous
step; they are not literals.

## The loop: observe -> ground -> act -> verify

```bash
cd "$SKILL_DIR/scripts/python"

# 1. observe
python3 -m app_harness windows
python3 -m app_harness snapshot --handle <handle> --max-depth 8 --max-elements 1200

# 2. ground on a control (prefer runtime_id from the snapshot)
python3 -m app_harness get-value --handle <handle> --runtime-id <runtime_id>

# 3. act
python3 -m app_harness invoke --handle <handle> --runtime-id <runtime_id>

# 4. verify: re-snapshot, or read the control/file back
python3 -m app_harness snapshot --handle <handle> --max-elements 300
```

### `windows`

Prints only visible top-level windows that have a title. Pick the decimal
`handle` string, or select by `--title` (case-insensitive substring) and/or
`--process` (`EXCEL.EXE`; normalization makes `EXCEL` match too). Title
substring can match several windows: the bridge prefers the foreground match,
then an exact title, then the first candidate. Prefer `--handle` for multi-step
work.

### `snapshot`

```bash
python3 -m app_harness snapshot --handle <handle> --max-depth 8 --max-elements 1200
python3 -m app_harness snapshot --title "Book1 - Excel" --process EXCEL.EXE --json
```

Text output is one line per element, indented by depth:

```text
control_type<TAB>name<TAB>automation_id<TAB>runtime_id
```

Each JSON element carries `runtime_id`, `control_type`, `name`,
`automation_id`, `class_name`, `value`, `enabled`, `offscreen`, `bounds`, and
supported `patterns`. `id` is snapshot-local; `runtime_id` is short-lived.
Offscreen elements **and their subtrees** are omitted unless
`--include-offscreen` is passed. If the control you need is missing, raise the
budget or target it by `automation_id`/`name` (selector search is independent of
the snapshot budget).

### `screenshot`

```bash
python3 -m app_harness screenshot --handle <handle> --path /tmp/shot.png --mode window
python3 -m app_harness screenshot --path /tmp/screen.png --mode screen
```

`--mode window` uses `PrintWindow` and falls back to screen capture; `screen`
captures the virtual desktop (all monitors). Without `--path` the client writes
to the Linux temp dir. The tool returns the **Windows** path it wrote, e.g.
`\\wsl.localhost\<distro>\tmp\shot.png`, which is the same file at
`/tmp/shot.png` in WSL. There is no OCR or vision inside the bridge: read the
image with your own tools.

## Targeting elements

Selectors are exact unless noted:

- `--runtime-id 42.1234.1` — UIA runtime id from a fresh snapshot. Best choice.
- `--automation-id SaveButton` — exact AutomationId; add `--control-type Button`
  when the id is reused across control types.
- `--name "Save"` — exact UIA Name equality (**not** a substring). Repeated names
  such as `OK` or `Close` are ambiguous.
- `--control-type` — UIA programmatic name without the prefix: `Button`, `Edit`,
  `MenuItem`, `TabItem`, `TreeItem`, `Pane`, `Window`, `Document`, ...
- Selectors are resolved with a full UIA subtree search from the window, so they
  also work when the control was omitted from a truncated snapshot. That does not
  make a stale `runtime_id` valid.

Re-snapshot after anything that recreates controls: opening/closing dialogs,
switching sheets or modes, navigating, reopening a document. If a `runtime_id`
stops resolving or you get `No element found matching ...`, re-snapshot instead
of guessing. The bridge resolves the window on every call, so a handle can go
stale after the app closes and reopens.

## Safe action ladder

Use the most semantic action that works, then verify with a read-back.

1. **`invoke`** — acts on the control's declared UIA pattern.

   ```bash
   python3 -m app_harness invoke --handle <handle> --runtime-id <runtime_id> --pattern Invoke
   ```

   The default pattern tries `Invoke`, `Toggle`, `SelectionItem`, `ExpandCollapse`,
   `LegacyIAccessible` until one is supported; `--pattern auto` behaves the same.
   `ExpandCollapse` **toggles** an expanded node closed. Use `--pattern Toggle` for
   a checkbox.

2. **`set-value` / `get-value`** — UIA Value pattern only.

   ```bash
   python3 -m app_harness set-value --handle <handle> --runtime-id <runtime_id> --value 'new text'
   python3 -m app_harness get-value --handle <handle> --runtime-id <runtime_id>
   ```

   `set-value` fails if the control has no Value pattern or is read-only.
   `get-value` falls back to the control's Name when no Value pattern exists.
   Many edit fields only commit on focus loss or Enter: send `{TAB}` or `{ENTER}`
   afterwards, then read back.

3. **`keys`** — PowerShell `SendKeys` notation, focused window by default.

   ```bash
   python3 -m app_harness keys --handle <handle> --keys '^s'       # Ctrl+S
   python3 -m app_harness keys --handle <handle> --keys '{TAB}{ENTER}'
   python3 -m app_harness keys --handle <handle> --keys '%{F4}'     # Alt+F4
   ```

   `^` Ctrl, `%` Alt, `+` Shift, `~` Enter; special keys in braces (`{TAB}`,
   `{ESC}`, `{DEL}`, `{F4}`); escape literals as `{+}`, `{^}`, `{%}`, `{~}`.
   The client focuses the target first (150 ms). `--no-focus` is best-effort and
   often does not reach the app. The Python CLI has no clipboard command. The raw
   dispatcher does implement `clipboard_set` / `clipboard_get`, but they are
   undocumented in `references/protocol.md` and draft — do not rely on them or describe
   them as supported.

4. **`click`** — last resort. Coordinates are relative to the outer window
   rectangle (title bar included) unless `--absolute` (screen coordinates).

   ```bash
   python3 -m app_harness click --handle <handle> --x 120 --y 48
   ```

   This moves the real cursor and emits global mouse events. It can hit whatever
   is actually on top.

An action returning `invoked: true` / `clicked: true` only means input was
delivered. Verify with `get-value`, a fresh `snapshot`, an Excel `read`, or a
saved file read back through another path. A success return is not evidence the
bytes reached disk.

## Walkthrough: drive an app end to end

Goal: put text into Notepad, read it back, then close the window. The exact
`runtime_id` comes from the snapshot; do not hardcode one from another session.

```bash
cd "$SKILL_DIR/scripts/python"

# 0. Launch the app if it is not already open.
powershell.exe -NoProfile -Command 'Start-Process notepad.exe'

# 1. Find the window and capture its decimal handle.
python3 -m app_harness windows
# 123456    NOTEPAD.EXE    Untitled - Notepad

# 2. Snapshot the window. This is the perception step.
python3 -m app_harness snapshot --handle 123456 --max-depth 6 --max-elements 400 --json
# Find an element whose control_type is Edit or Document and whose patterns include
# Value. Use its runtime_id in the next step.

# 3. Act through the control.
python3 -m app_harness set-value --handle 123456 --runtime-id <runtime_id> --value 'hello from app-harness'

# 4. Verify: read the control back, then take a fresh snapshot.
python3 -m app_harness get-value --handle 123456 --runtime-id <runtime_id>
python3 -m app_harness snapshot --handle 123456 --max-depth 6 --max-elements 400

# 5. If the control has no Value pattern, click into it and type instead.
python3 -m app_harness click --handle 123456 --x 200 --y 120
python3 -m app_harness keys --handle 123456 --keys 'hello from app-harness'
python3 -m app_harness get-value --handle 123456 --runtime-id <runtime_id>

# 6. Clean up. Close with Alt+F4 and handle any save prompt, or close it by hand.
python3 -m app_harness keys --handle 123456 --keys '%{F4}'
```

What each step establishes:

- `windows` gives the handle; re-run it if the app restarts.
- `snapshot --json` gives control identity and supported patterns; its
  `runtime_id` values are valid only for that snapshot.
- `set-value` is the semantic action; if it fails, step 5 focuses the control and
  types. `get-value` is the immediate read-back; a fresh snapshot is the stronger
  check that the UI state changed.

## Excel COM recipes

Address a workbook by name or full path (case-insensitive), a sheet by name (or
1-based index string), and a range in A1 notation. Excel must already be open
for every action except `open`; `open` attaches to a running
`Excel.Application` instance or creates one.

```bash
cd "$SKILL_DIR/scripts/python"

python3 -m app_harness excel open --path '/mnt/c/work/book.xlsx'
python3 -m app_harness excel info --workbook book.xlsx
python3 -m app_harness excel read --workbook book.xlsx --sheet Sheet1 --range A1:C3
python3 -m app_harness excel write --workbook book.xlsx --sheet Sheet1 --range A1:C3 \
  --values-json '[[1,2,3],[4,5,6]]'
python3 -m app_harness excel save --workbook book.xlsx                 # in place
python3 -m app_harness excel save --workbook book.xlsx --path '/mnt/c/work/copy.xlsx'
python3 -m app_harness excel close --workbook book.xlsx                # does not save
python3 -m app_harness excel close --workbook book.xlsx --save
python3 -m app_harness excel close --quit                              # quit EXCEL.EXE
```

Semantics that matter:

- **Paths**: `--path` values are translated for Windows (`/mnt/c/...` -> `C:\...`,
  other absolute Linux paths -> `\\wsl.localhost\<distro>\...`). `--values-file`
  is read locally in WSL, so keep that one a Linux path and put only the JSON
  array in it.
- **open**: refuses a missing file; makes Excel visible (`Visible = true`);
  disables alert dialogs; returns `workbook`, `path`, `sheets`, `active_sheet`,
  `charts`. A workbook from an untrusted/UNC location can open in Protected View
  or read-only.
- **read**: returns `values` as a 2D array (`[[...]]` even for one cell), plus
  `rows`, `columns`, `sheet`, `range`, `formula`. Values are `Range.Value2`, so
  you get computed values, not formula text; empty cells are `null`.
- **write**: `--values-json` (or `--values-file`) must fill the range **exactly**
  — `rows * columns` must equal the range cell count — or the adapter throws
  `values shape RxC does not match range ...`. A 1D array is treated as one row.
  Writes go through `Value2`; write literal values, not formula strings.
- **save without `--path`**: saves in place; fails for a never-saved workbook
  (`... has not been saved yet; provide payload.path.`).
- **save with `--path`**: performs `SaveAs(..., 51)` (xlsx). It **renames the open
  workbook to the new path**; later calls must target the new name/path. The
  original file on disk is unchanged. Format 51 is forced, so do not use this to
  produce `.csv`, `.xls`, or macro-enabled workbooks.
- **close**: `save` defaults to false, so unsaved edits are discarded.
  `--save` saves first. `--quit` quits the Excel instance; with `save: true` it
  first saves **all** open workbooks, and with `DisplayAlerts` off, other unsaved
  workbooks can be lost. Treat `close --quit` as destructive to every workbook
  in that Excel instance. A close against a non-running Excel returns
  `{"closed": false, "quit": false}` without an error. A successful close with
  `--quit` returns `{"closed": true, "quit": true}`.
- **Work on a copy.** Test on disposable workbooks; macros and external links can
  run on open depending on Trust Center settings.
- **Serialize calls.** Each call is a separate PowerShell process doing COM
  `GetActiveObject`/`New-Object`; overlapping Excel calls can race, block, or hit
  a modal dialog. Never run two `excel_*` commands concurrently.
- **CLI gaps**: `excel_attach` and `excel_recalculate` exist in the adapter but
  have no CLI subcommand. Use the raw protocol for them if needed.
- **Full sequence in code**: `scripts/excel_smoke.ps1` / `references/excel-smoke.md` demonstrates open,
  read, write, SaveAs, close, reopen, and read-back against a disposable copy:

  ```bash
  cd "$SKILL_DIR"
  WB_WIN="$(wslpath -w '/mnt/c/work/book.xlsx')"
  SCRIPT_WIN="$(wslpath -w scripts/excel_smoke.ps1)"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$SCRIPT_WIN" -WorkbookPath "$WB_WIN"
  ```

## Raw protocol fallback

Use this when implementing another client, when the Python package is
unavailable, or for an adapter action with no CLI subcommand. The dispatcher is
`scripts/powershell/AppHarness.ps1`, callable through the
`\\wsl.localhost` UNC path.

```bash
cd "$SKILL_DIR"
HARNESS="$(wslpath -w scripts/powershell/AppHarness.ps1)"
powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File "$HARNESS" -Action list_windows -PayloadJson '{}'
```

Success envelope:

```json
{"ok": true, "action": "list_windows", "data": {"windows": []}}
```

Failure envelope (non-zero exit):

```json
{"ok": false, "action": "snapshot", "error": {"type": "...", "message": "...", "detail": "..."}}
```

Handles are decimal strings. Actions: `list_windows`, `snapshot`, `screenshot`,
`invoke`, `set_value`, `get_value`, `click`, `send_keys`, `excel_open`,
`excel_attach`, `excel_info`, `excel_read`, `excel_write`, `excel_save`,
`excel_close`, `excel_recalculate`. Payload field names use snake_case
(`runtime_id`, `control_type`, `process_name`, `max_depth`). The Python client
translates `path`, `output`, and `save_as` values to Windows paths; raw calls do
not, so pass Windows paths yourself.

## Safety and failure modes

- **Live desktop, foreground-first.** Clicks and SendKeys are global OS input.
  Check `foreground` in `windows` and do not drive the desktop while the user is
  typing. UIA `invoke`/`set_value` often avoid focus, but nothing guarantees it.
- **No sandbox, approval, policy, or audit.** It runs as the signed-in Windows
  user; anything that can start PowerShell in that session can drive the desktop.
- **Screenshots can capture secrets** and are not redacted. Prefer snapshots;
  delete temp images when done.
- **Destructive by default**: `save` overwrites, save-as renames the open
  workbook, `close` without save discards edits, `close --quit` can discard every
  unsaved workbook, `keys` can fire shortcuts (`^s`, `%{F4}`), and `click` can hit
  the wrong window. Ask before doing these against real files; use copies.
- **Interactive session required.** A locked, disconnected, or RDP-suspended
  session breaks UIA and screenshots. UAC/secure-desktop and elevated windows are
  outside the normal boundary.
- **No waits or events.** Poll by re-snapshotting/reading; expect races after an
  action. The Python client kills a call after 120 s (`AppHarnessBridge(timeout=...)`),
  but UIA itself has no protocol-level timeout, and a hung app can leave an action
  half-applied.
- **PowerShell 5.1 quirks**: ASCII-only source; deep/odd JSON can truncate at the
  dispatcher's serialization depth; non-ASCII text can be mangled through
  interop. Keep payloads ASCII and prefer `wslpath -w` over hand-written `\\` paths.
- Every adapter is a draft. Run the relevant smoke path before depending on an
  action.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `powershell.exe: command not found` | WSL interop disabled or PATH missing Windows dirs. Test `powershell.exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'`; set `APP_HARNESS_POWERSHELL` to the full `powershell.exe` path. |
| `No window found matching ...` | Window is not visible/titled, or title/process mismatched. Run `windows` and use `--handle`. Titles are case-insensitive substrings; process names are normalized (`EXCEL` == `EXCEL.EXE`). |
| `No window exists for handle '...'` | Stale handle: app closed/reopened. Re-run `windows`. |
| Snapshot nearly empty, bounds `-32000` | Target is minimized or cloaked. Restore/activate it, then re-snapshot. |
| `truncated: true` | Depth/element budget cut the tree. Raise `--max-depth`/`--max-elements`, or target controls by `--automation-id`/`--name` (search is independent of the snapshot budget). |
| `No element found matching ...` | Name equality is exact and control-type names are UIA names. Re-check with a fresh snapshot; stale `runtime_id` is the usual cause. |
| `Element does not support the Value pattern` / `read-only` | Use `keys` to type into it, or `invoke` the control that commits the edit. |
| `Element does not support an invoke-compatible pattern` | Custom/canvas control. Screenshot, then use `click` and verify. |
| `Excel is not running.` | `excel_read/info/save/close` require an instance. Run `excel open` (or open Excel manually); then retry. `excel_attach` via raw protocol attaches to the active workbook. |
| `No workbook is open in Excel.` / `Workbook 'x' is not open in Excel.` | Pass `--workbook` with the open name/path. After SaveAs, the workbook's name is the new path — target that. |
| `Workbook not found: ...` | Path translation/quoting. Convert with `wslpath -w`, single-quote paths with spaces. |
| `Worksheet 'x' was not found` | Check `excel info` sheet names (spaces matter); a numeric string selects by 1-based index. |
| `values shape RxC does not match range ...` | Range cell count must equal rows x columns exactly. |
| `Save directory does not exist` | Create the target Windows directory first; SaveAs does not create it. |
| Excel opens in Protected View / read-only | Unblock the file or move it to a trusted location; prefer a local copy over a UNC path. |
| Call hangs or times out | A modal Excel/Office dialog or hung UIA provider. Dismiss the dialog on the desktop, then retry; the client's default timeout is 120 s. |
| Lingering `EXCEL.EXE` | `excel close --quit`; if it still will not exit, `taskkill.exe //IM EXCEL.EXE //F` (forces exit and loses unsaved data). Check with `windows`. |
| Script blocked from `\\wsl.localhost` | Execution policy or security software blocks UNC scripts. Copy the skill directory to a Windows drive and point `APP_HARNESS_PS1` at it. |
| Wrong window receives keys | Focus changed after selection. Check `foreground`; re-select by handle; avoid `--no-focus` unless proven. |
| Garbled non-ASCII input | PS 5.1/interop encoding. Keep `--keys`/values ASCII where possible. |
| `returned invalid JSON` | PowerShell warnings before the JSON, or a profile side effect. The client uses `-NoProfile`; run the raw command to see stdout/stderr. |

## Known limits

- **Windows-only**, and only with an interactive session.
- **Stateless**: one process per call; no daemon, event subscription, session
  cache, or wait primitive. Re-observe instead of sleeping blind.
- **No vision/OCR**: screenshots are bytes; you or your model must interpret them
  and map findings back to UIA targets or coordinates.
- **No CLI clipboard command**: the raw dispatcher has draft `clipboard_set` /
  `clipboard_get` actions, but they are undocumented in `protocol.md` — treat them
  as unsupported. Also no browser DOM/CDP adapter (use `browser-harness`), no app
  profiles, no verification DSL, no approval engine.
- **Foreground input caveat**: coordinate clicks and SendKeys are global. UIA
  patterns can avoid focus but are not guaranteed to.
- **Coverage varies**: canvas, games, Java, remote-desktop, and custom-drawn
  surfaces may expose an empty tree; fall back to screenshot + click.
- **Draft adapters**: missing modules or actions are scaffolding, not supported
  features. Run the relevant smoke path for each action you depend on.
