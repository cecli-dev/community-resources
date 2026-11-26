# Output fields

Every command accepts `--json`. Read these fields instead of guessing.

## Envelope

```json
{"ok": true, "action": "snapshot", "data": {}, "error": null, "health": "ready", "notes": []}
```

- `ok` - false when refused or failed.
- `error` - `{"type": "...", "message": "...", "details": {...}}` or null.
- `health` - `ready`, `degraded`, or `unavailable`.
- `notes` - non-fatal degradations, omitted when empty. A snapshot that was cut
  reports one note per cause, e.g. `snapshot cut by max_elements (kept 1000)` or
  `snapshot cut by max_children (7 children dropped)`. A repeated screenshot
  within 1 s of an unchanged window reports `screenshot served from cache ...`;
  `screenshot` returns that as an `X-Cecli-Notes` response header instead.

Error `details` is optional and carries recovery hints:

- `candidates` - strings naming the closest elements, e.g.
  `["Button \"Save\" (id12)", "Button \"Save As\""]`. The human error line
  renders them as `(near: ...)`; `--json` keeps them under `error.details`.
- `last_observed` - what the target looked like before it vanished.
- `scope` - where the bridge searched, usually `window`.

Older bridges omit `details` entirely; never rely on it being present.

## Window (`windows`)

`handle`, `pid`, `process_name`, `title`, `class_name`,
`bounds {left, top, width, height}`, `foreground`, `enabled`, `dialog`.

`dialog` is true for a modal or owned popup window. `windows` keeps every
top-level window; `dialogs` returns only these records under `data.dialogs`.

## Element (`snapshot`)

| Field | Use |
|---|---|
| `id` | Run-scoped index for `--id`; do not reuse across runs |
| `parent`, `depth` | Tree shape |
| `runtime_id` | Stable-ish platform id; usable as `--runtime-id` |
| `control_type` | Role, e.g. `Button`, `Edit`, `MenuItem`, `Window` |
| `name` | Accessible name; often the visible label |
| `automation_id` | Developer-assigned id; best for repeatability |
| `class_name` | Win32 class, when present |
| `value` | Current text/value; `null` when sensitive |
| `enabled` | False means actions will be refused |
| `offscreen` | True means scrolled out of view |
| `bounds` | Where the control sits on screen |
| `center` | Derived centre `{x, y}`; null when the backend reports no bounds |
| `patterns` | Supported accessibility patterns |
| `sensitive` | True means password-like; value never exposed |
| `path` | Role/name chain from the window root, e.g. `Frame[Title]/Panel/Button[Save]`; reusable with `--path` across runs |
| `scroll` | Scroll position and viewport share: `horizontal_percent`, `vertical_percent`, `horizontal_view_percent`, `vertical_view_percent`, plus `horizontal`/`vertical` flags. Absent when the control cannot scroll. |

`snapshot` prints TOON by default, which renders the **lean** record: `id`,
`parent`, `depth`, `control_type`, `name`, `value`, `enabled`, `offscreen`,
`sensitive`, `bounds`, `center`, `scroll`. Geometry stays compact there: `bounds` is
`"left,top,width,height"` and `center` is `"x,y"`, both null when the backend
reports no bounds. `scroll` is `"h,v"` (percentages, `-` for an unknown axis) and
null when the control cannot scroll. `--format lines` prints a tree of the same
elements (role,
name, value and flags).
`--json` and `--verbose` keep the full record above, with `bounds` as an object.

Snapshot wrapper: `window`, `elements[]`, `truncated`, `truncated_by`,
`children_cut`, `max_depth`, `max_elements`, `total_elements`.

- `truncated_by` - what stopped the walk (`depth`, `elements`, `children`, or
  another backend reason); `null` when the tree is complete.
- `children_cut` - true when a node's children were dropped for the depth or
  element budget, so the tree shape is incomplete below that node.

### Actionable mode

`snapshot --actionable` sends `actionable: true`. The bridge prunes anonymous
containers (panes that only group) and reparents their kept children, so the
payload is smaller but `id` and `parent` differ from a plain snapshot. Re-snapshot
before reusing run-scoped ids. A bridge that does not support the flag ignores
it; `help` reports support under `capabilities_matrix`.

## Find result

`app-harness find` returns `window`, `selector`, `matches` (the full match
count), `truncated`, and `elements[]` with `id`, `control_type`, `name`,
`value`, `path`. The bridge-side payload behind it uses `matches[]`,
`match_count`, `truncated`, `truncated_by`.

- `matches` / `match_count` - every element that matched, even when `--limit`
  capped the returned list.
- `truncated` - true when `--limit` hid matches; raise it and re-run.

`cell-at` returns `row`, `column`, `id`, `name`, `value`, `path`, and the raw
`result` envelope. `value` is the cell's content (`1`, `Fibonacci`, or an empty
cell's own name like `C4`). `id`, `name` and `path` come from the `element`
object and are null when the backend addresses the cell by pattern instead of a
snapshot record, which is the case on Windows and macOS. The `result.message`
always names the position and the sheet, and `verified` reflects whether the
backend could confirm the cell's own position.

## Action result

`action`, `delivered`, `verified`, `uncertain`, and optionally `value`, `message`,
`element`, `outcome`. `cell_at` is the main producer of `element` (`id`,
`name`, `value`, `path`).

- `delivered: true` - input reached the target or the pattern call returned.
- `verified: true` - a read-back confirmed the effect.
- `uncertain: true` - timeout; outcome unknown; never auto-retried.
- `outcome` - which path actually fired: `accessibility` (a semantic pattern or
  action), `pointer` (synthetic click or wheel), `keystroke` (synthetic keys), or
  `none`. Absent when a timeout left the path unknown. Read it when a result is
  `delivered` but nothing changed: a `pointer` outcome means coordinates were
  used, so the target may have moved or been covered.

`click`, `double_click`, `right_click`, `hover` and `drag` report the path they
used through `outcome`: `accessibility` for a semantic action, `pointer` when the
element centre or an explicit point was used. `button` and `count` only matter on
the pointer path. `select` returns `unsupported` with a coordinate hint when the
backend has no selection pattern.

`cell_at`, `set_value`, and `scroll_to` are the actions that verify most often.
`scroll_to` reads the position back and reports `verified: false` when the backend
cannot land the requested percentage. `click` and
`invoke` normally report `delivered: true, verified: false`: an accessibility
activation is asynchronous and has no readable result, so confirm it with a fresh
snapshot. `keys` always reports `verified: false` (outcome `keystroke`) and its
target is only an enabled/password guard — the characters go to whatever control
already has focus.

`type_text` and `edit_text` choose their path at runtime: value write
(`accessibility`), replace-and-type (`keystroke`), or clipboard paste. They
usually report `delivered: true, verified: false`, so read the control back with
`get_value`.

On AT-SPI, `delivered` only means the accessibility action was called. Toolbar
`Section`s often expose one unnamed action that does nothing, so treat
`verified: false` as "no observable effect" and verify by shortcut, file, or
screenshot instead. `activate` is verified only when the focus probe passes.

`activate` is verifiable only as `delivered: true` plus a later `windows` check of
`foreground`. An AT-SPI `invoke` that has no readable effect reports
`verified: false` and names the action index it used.

## Dialogs

`app-harness dialogs --json` returns `data.dialogs[]` of the same window records,
filtered to `dialog: true`. Older bridges answer `not_found`; the client then
falls back to filtering `windows` by `dialog` or dialog-like class names
(`#32770`, `NUIDialog`, `MsoDlg`).

`accept_dialog(selector=None, button=None)` and `cancel_dialog(selector=None)`
pick a dialog by title fragment or handle (the foreground one by default) and
press a standard button; `button` overrides the label. `dismiss_dialogs()`
cancels every open dialog until none remain. All three return action results,
and their `message` names the button that was pressed. Re-read `dialogs`
afterwards, because accepting one dialog can reveal another.

## Spreadsheet helper values

The spreadsheet helpers return model objects, not bridge envelopes:

- `value(row, column)` - the cell text as a string.
- `cell(row, column)` - the raw `ActionResult`, including `element` when the
  backend resolved the cell.
- `read_range("A1:B2")` - row-major `list[list[str]]`; an open-ended range (`A:C`)
  raises `unsupported_range`.
- `sheet_names()` - tab names in tab order, or `sheet_not_found` when no tab
  matched.
- `paste_tsv`, `set_cell`, `goto`, `select_range`, `activate_sheet`, `cancel_edit`
  - `ActionResult`.
- `is_editing()` - boolean probe; false when the backend cannot answer.

The helpers raise `unsupported_app` when app detection fails, and
`clipboard_unavailable` when the paste path needs a clipboard tool that is
missing.

## Error kinds

| Type | Meaning |
|---|---|
| `bridge_unavailable` | No healthy bridge |
| `version_mismatch` | Client/bridge versions differ |
| `unauthorized` | Missing or wrong token |
| `invalid_request` | Malformed payload |
| `not_found` | Unknown route |
| `backend_error` | Platform call failed |
| `unsupported` | No backend for this platform |
| `no_permission` | OS automation permission missing |
| `elevated_target` | Target integrity is higher than the bridge |
| `capture_excluded` | Window blocks capture |
| `input_blocked` | Disabled, sensitive, or refused |
| `target_not_found` | Selector matched nothing |
| `stale_target` | Reference from an older snapshot |
| `uncertain` | Timed out |
| `unsupported_app` | Spreadsheet app could not be detected |
| `unsupported_feature` | Recipe lacks the selector this helper needs |
| `unsupported_range` | Open-ended range where a bounded block is required |
| `sheet_not_found` | No sheet tab matched the name |
| `clipboard_unavailable` | No supported clipboard tool on this machine |
| `interop_failed` | WSL forwarding requested but no usable Windows Python |
