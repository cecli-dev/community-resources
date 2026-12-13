---
name: app-harness
description: "Drive any native desktop window through the app-harness CLI: run one Python script against one bridge connection to snapshot the accessibility tree, read values, and act with real input (invoke, click, type, keys, dialogs, spreadsheet cells). Application-agnostic. Use when a GUI has no usable API or file format. Not for web pages (use browser-harness) or plain file/API work."
allowed-tools: Bash(app-harness:*), Bash(python3 -m cecli.helpers.app_harness.cli:*), Bash(ce-underscore:*), Bash(powershell.exe:*), Bash(wslpath:*), Bash(cd:*)
---

# app-harness

Use app-harness to read and operate a native application window when there is no
API or usable file format. It exposes the OS accessibility tree and sends real
input to real controls.

Work in one loop: **snapshot -> act -> verify**. Never act on a window you have
not snapshotted in this run.

## When to use it

| Situation | Do this |
|---|---|
| Web page, logged-in session, JS-rendered UI | `browser-harness` |
| HTTP API, file on disk, database | `curl` or file tools |
| Document/file format you can parse | a file library |
| GUI-only task: native app, dialogs, LoB tool | **app-harness** |
| Electron page content | `browser-harness` over CDP when the app can be relaunched with `--remote-debugging-port=N`; app-harness reaches only the app frame |

If a cheaper route exists, take it.

## Open the app and find its window

Start the app through `app-harness launch` (or a shell command), then locate or
close what it opened.

```bash
app-harness launch notepad.exe --json    # spawn without shell, wait for window
app-harness state --json                 # bridge alive? backend? capabilities
app-harness windows --json               # title, handle, pid, process, dialog
app-harness close --window "<title>"     # graceful close (WM_CLOSE / AX / X11)
```

- `state` exits 4 when no bridge is running; add `--ensure-bridge` to the same
  command to start one.
- Match windows on title (case-insensitive substring), process name, or handle.
  Prefer the narrowest match, and use the handle when titles collide.
- A modal dialog is its own top-level window. Target it directly; `windows()`
  marks it with `dialog: true`.

## Read information from it

`snapshot()` gives you the tree. Filter it in the script rather than dumping it
into your context.

```bash
app-harness snapshot --window "<title>" --max-elements 300
app-harness snapshot --window "<title>" --name "Text Editor"
app-harness snapshot --window 0x1A2B3C --json      # ambiguous titles
```

```python
snap = snapshot()
for element in snap.elements:
    if element.control_type == "Edit":
        print(element.name, element.value, element.bounds, element.center)

print(get_value(name="Text Editor").value)
print(locator("button[name='Save']").wait().selector())
```

Elements carry `control_type`, `name`, `value`, `enabled`, `offscreen`,
`bounds`, `center`, `path`, `automation_id`, and `patterns`. `bounds` and
`center` are always present when the backend reports geometry.

Formats: TOON (default, compact and lossless), `--format lines` (shape skim),
`--json` (full machine record). Budgets, filters, and truncation are explained
in `references/snapshots.md`.

## Act, then verify

Use the weakest action that works: `invoke` for buttons and menu items,
`set_value` for text fields, `click(at="center")` when a control has no invoke,
`keys` for shortcuts, coordinates only as a last resort.

```python
set_value(value="hello", name="Text Editor")
print(get_value(name="Text Editor").value)      # read back

locator("button[name='Save']").click()
locator("table_cell[name='B4']").double_click()
```

`delivered` means input was sent; `verified` means it was confirmed. Confirm
with a read-back or a fresh snapshot after any action that changes the UI.

Action list, pointer and text-entry semantics, and key syntax:
`references/actions.md`.

## Script mode is the default

One Python program runs against one bridge connection. `--window` sets the
default target, so helpers can omit it.

```bash
app-harness --window "Untitled - Notepad" - <<'PY'
snap = snapshot()
print([e.name for e in snap.elements if e.control_type == "Button"])
print(set_value(value="hello", name="Text Editor"))
PY
```

Namespace: `state`, `windows`, `launch`, `close`, `snapshot`, `find`,
`locator`, `wait_for`, `cell_at`, `invoke`, `set_value`, `get_value`,
`wait_for_value`, `click`, `double_click`, `right_click`, `hover`, `drag`,
`select`, `scroll_into_view`, `type_text`, `edit_text`, `keys`, `send_keys`,
`focus`, `scroll`, `scroll_to`, `activate`, `dialogs`, `accept_dialog`,
`cancel_dialog`, `dismiss_dialogs`, `spreadsheet`, `paste_tsv`,
`set_clipboard`, `get_clipboard`, `screenshot`, `emit`, `expect`, `refresh`.

- Every action returns an `ActionResult` with `delivered`, `verified`,
  `outcome`, `message`, and `value`.
- Synthetic keystrokes return `verified=False`; call `wait_for_value` (or pause
  briefly and read the control back) before trusting the result.
- `emit(payload)` prints one JSON document at the end; `expect(condition,
  message)` stops the script when an assertion fails.
- Exit 2 means an action was refused; exit 3 means one was delivered but not
  verified. `sys.exit(0)` once your read-back proves the outcome.

## Discover capabilities and recipes

The bridge documents itself. Prefer `help` over guessing argument names,
selector kinds, or field meanings.

```bash
app-harness help                    # endpoints, actions, selectors, errors
app-harness help --json             # machine form, incl. capabilities_matrix
app-harness help --list-apps        # recipe keys (no bridge needed)
app-harness help --app <key>        # that app's selectors, chords, traps
app-harness recipes                 # alias; merged with bridge help
```

Recipes are `.yml` files. Bundled defaults live in
`cecli/helpers/app_harness/recipes/defaults/`; external recipes are loaded from
`~/.cecli/app-recipes/`, `~/.agents/app-recipes/`,
`<project>/cecli/app-recipes/`, `<project>/.cecli/app-recipes/`, and
`<project>/.agents/app-recipes/` (later files override earlier keys). Read one
with `help --app <key>`; the App Harness docs describe the schema.
Run `state` first: `help` reads from the running bridge, and `capabilities`
says whether optional features (server-side `find`, `cell_at`, actionable
snapshots, `dialogs`) are available in this build.

## When something fails

| Signal | Next step |
|---|---|
| `bridge_unavailable` | add `--ensure-bridge` |
| `target_not_found` | re-snapshot; use the `near:` hints or `element.selector()` |
| `stale_target` | re-snapshot, or switch from `--id` to a name or selector |
| `input_blocked` | dismiss any dialog, bring the window forward, retry |
| `uncertain` (exit 3) | observe before retrying; never retry blind |

Exit codes and the full recovery table: `references/troubleshooting.md`.

## Guardrails

- Do not touch password or sensitive fields; there is no override.
- Do not guess coordinates when the tree has the control.
- Do not run destructive actions (`Save`, `Delete`, `Send`) without knowing the
  document state and confirming the target.
- Do not automate a locked or signed-out desktop; trees are empty there.
- Kill stray bridge or app processes by PID, not `pkill -f`.

## References

- `references/actions.md` - verbs, pointer semantics, text entry, key syntax
- `references/snapshots.md` - formats, filters, truncation
- `references/selectors.md` - selector grammar, find/wait, stable naming
- `references/dialogs.md` - dialog windows, `input_blocked`, accept/cancel/dismiss
- `references/spreadsheets.md` - `cell-at`, `spreadsheet()` helper, ranges, TSV paste
- `references/troubleshooting.md` - exit codes and recovery table
- `references/wsl-interop.md` - `--host windows` / `--interop` forwarding to Windows
- `references/output-fields.md` - JSON field meanings
