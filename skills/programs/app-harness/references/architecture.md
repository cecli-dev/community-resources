# Architecture (draft)

This document describes the intended architecture of App Harness and separates
what the draft protocol exposes from what is still design work. The wire contract
is [protocol.md](protocol.md); this document explains why it looks that way.

## Scope

App Harness automates Windows desktop applications for an external caller such as
an agent or a script. It is not a general RPA product, a remote desktop protocol,
or a sandbox. It is a small bridge that turns a JSON action into an operating
system call and returns structured evidence.

Design goals:

- Prefer semantic control identity over pixels.
- Keep the caller stateless and the bridge replaceable.
- Return enough structure for the caller to verify an action, not just a boolean.
- Make privileged or destructive behavior explicit and easy to gate later.
- Support one-shot CLI calls now and a persistent daemon later without changing
  the JSON envelope.

Non-goals for this draft:

- Cross-platform desktop support.
- A model runtime or planner inside the bridge.
- Pixel-perfect visual grounding for arbitrary canvases.
- Unattended operation on a user's primary desktop.

## Layers

The bridge has three conceptual layers: perception, action, and verification.
Only perception and action are represented directly in the protocol today.
Verification is mostly caller-side.

### Perception

Perception answers two questions: which window is the target, and what controls
does it expose?

#### Window discovery

`list_windows` returns a `Window` record per top-level window: decimal handle,
process id, process name, title, class name, bounds, foreground flag, and enabled
flag. Handles are encoded as decimal strings so JavaScript and PowerShell can
round-trip them without precision loss.

Handles are session-local and short-lived. A closed and reopened application can
reuse a handle. Callers should resolve the window at the start of a task, confirm
process name and title, and expect the bridge to resolve again on every call.

The protocol also allows a `title` substring plus optional `process_name` instead
of a `handle`. That is convenient for scripts but ambiguous when several windows
share a title. Prefer `handle` for multi-step work.

#### Accessibility tree snapshot

`snapshot` walks the UIA tree and flattens it into an `elements` array. Each element
carries:

- `id`: a snapshot-local identifier such as `e12`.
- `runtime_id`: the UIA runtime identifier, used for targeting.
- `parent_id`, `depth`, and `index`: structure without a nested payload.
- `control_type`, `name`, `automation_id`, `class_name`: identity and semantics.
- `value`, `enabled`, `offscreen`, `bounds`: state and geometry.
- `patterns`: supported UIA action patterns such as `Invoke` or `LegacyIAccessible`.

Defaults are `max_depth: 8`, `max_elements: 1200`, and
`include_offscreen: false`. The response reports `truncated` and `element_count`
so the caller can tell whether the budget cut the tree. A truncated tree can omit
the control the caller needs; raising the limits is not always the right fix,
because a larger tree costs tokens and adds ambiguity. Scoping to a window or
subtree, or using an app profile with known selectors, is usually better.

Treat `id` as valid only for the snapshot that produced it. Treat `runtime_id` as
short-lived too: re-snapshot after mutations that recreate controls, switch
screens, or reopen documents. If a runtime id stops resolving, re-snapshot rather
than guessing a replacement.

#### Screenshots

`screenshot` captures a window or the full screen to a Windows path and returns
the path, width, and height. `mode` defaults to `window`; `screen` includes
overlapping windows and the desktop.

Screenshots are for human inspection, visual assertions, and vision fallback.
The protocol does not include OCR or image analysis. A caller that needs vision
grounding must send the image to its own model and map results back to
coordinates or UIA elements. This keeps the bridge small and avoids a hidden
model dependency.

#### Representation budget and compression

Raw UIA trees are repetitive. A production bridge should prune the tree before
sending it to a model: drop non-interactive containers, collapse duplicate
elements, keep names and values, and preserve enough structure to reason about
layout. The draft protocol has depth and element budgets only; compression is a
roadmap item.

The evidence for investing here is in [research.md](research.md): on 358 OSWorld
tasks, screenshot-only observations scored 7.0%, a linearized accessibility tree
scored 15.6%, and a compressed tree scored 20.7%. Compression also reduced input
tokens to about 22% of the linearized tree. The exact numbers are model- and
benchmark-specific, but the direction is consistent: structured text is the
primary signal, and compression is not cosmetic.

### Action

Actions should be selected from most semantic to least semantic.

1. `invoke` a UIA pattern. `Invoke`, `Toggle`, `Select`, `ExpandCollapse`, and
   similar patterns act on the control's declared behavior rather than a point.
2. `set_value` or `get_value` when the control exposes a value pattern. This is
   appropriate for edit fields and some document surfaces.
3. `send_keys` when keyboard input is the only way to drive the control. Keys use
   PowerShell `SendKeys` notation and can target the window with `focus: true`.
4. `click` at window-relative coordinates, or absolute screen coordinates when
   `absolute: true`. This is the last resort for native apps and the normal path
   for canvas-like surfaces after vision grounding.

A click returning `clicked: true` only means the input was delivered. It does not
mean the application did what the caller intended. That is why action results
should be paired with a state read-back.

#### Excel COM path

Excel has a richer object model than the UIA tree. Range reads, range writes,
workbook metadata, recalculation, save, and close are better expressed through
COM than through cell-by-cell UIA traversal. The protocol's `excel_*` actions are
that path: `excel_open`, `excel_attach`, `excel_info`, `excel_read`, `excel_write`,
`excel_save`, and `excel_close`.

Bulk range values are the important design choice. One `excel_read` for
`A1:C3` is cheaper and more reliable than nine tree reads and nine value calls.
Likewise, one `excel_write` with a two-dimensional array avoids a per-cell loop.

Save semantics are draft-critical. `excel_save` with a path implies save-as; without
a path it saves the current workbook. `excel_close` should not silently save.
Callers should work on copies when testing, and should treat save and close as
destructive actions.

#### Browser DOM/CDP path (roadmap)

Web content inside a browser is often better addressed through the DOM or the
Chrome DevTools Protocol than through the browser's UIA tree. A future adapter
could expose DOM selectors and page-level reads, and preserve the same element
and verification model. This is not in the current protocol. It is listed here
so the router design leaves room for it without changing the envelope.

#### Background input

UIA patterns can often act without foreground focus. `invoke`, `set_value`, and
`get_value` are the best candidates. `send_keys` explicitly has a `focus` flag and
defaults to focusing the target. `click` is delivered as pointer input and is
usually a foreground action.

True background input is an OS and application capability question, not just a
bridge feature. Some applications accept window messages; many do not. A future
daemon can choose UIA patterns or message-based input where supported, and fall
back to foreground input only with policy approval. This draft should be treated
as foreground-first.

### Verification

Perception and action alone produce brittle automation. Verification is the layer
that decides whether an action achieved its intended state.

A useful ladder:

- L0: the action call returned success. Weakest; says nothing about the app.
- L1: the action's immediate result matches an expectation, such as a value read
  back from the same control.
- L2: application state read back through a different path, such as re-reading an
  Excel range after save or re-snapshotting a dialog state.
- L3: an independent system of record agrees, such as a saved file on disk, a
  database row, or an API read. Strongest; also the most work.

Current division of responsibility:

- The bridge returns action results and, for Excel, read data.
- The caller decides what to verify and when to retry.
- There is no `verify` action and no declarative postcondition in the protocol.

Roadmap: app profiles should carry small verification recipes, for example
"after `excel_save`, read `Dashboard!Z1` and compare" or "after clicking Save,
a dialog with title `Confirm` must not be present". A daemon could also expose
UIA events and window changes so the caller can wait for a condition instead of
sleeping.

The evidence for independent read-back is not theoretical. In OpenAdapt's
reported fault-injection study, an agent claimed success on all 30 bad saves,
while reading the saved record back caught 25 of 30. A screen showing "Saved" is
not a substitute for reading the system of record. See [research.md](research.md).

## Accessibility-first router

The router decides how to ground an action. The intended order is:

```text
incoming action
      |
      v
 app profile override?  -- yes --> profile-specific path
      | no
      v
 UIA control match?     -- yes --> invoke / set_value / get_value
      | no
      v
 COM object model?      -- yes --> Excel or Office adapter
      | no
      v
 DOM / CDP?             -- yes --> browser DOM (roadmap)
      | no
      v
 OCR available?         -- yes --> text boxes + coordinates (roadmap)
      | no
      v
 screenshot + vision    -- yes --> model grounding (caller-side)
      | no
      v
 coordinate click       -- last resort
```

Why UIA first:

- It is deterministic compared with pixel matching.
- It survives theme, DPI, and window-size changes better than coordinates.
- It exposes semantics (name, control type, patterns) that a model can reason about.
- It is usually much cheaper in tokens than a screenshot plus a vision call.

When UIA fails:

- Custom-drawn controls, games, canvas editors, and some Java or remote-desktop
  surfaces expose an empty or misleading tree.
- Virtualized lists may expose only visible items; scrolling changes the tree.
- Elevated windows and secure desktops are outside the normal UIA boundary.
- A hung application can block a UIA call.

That is what the lower tiers are for. The router should record which tier produced
a result so the caller knows how much confidence to place in it.

For Excel, the profile can bypass the generic router and go straight to COM for
range operations. The order above is a default, not a rule that forces every app
through every tier.

## App profiles

A profile describes how to recognize and operate one application. The format is
not implemented; the shape below is a draft.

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

Profile responsibilities:

- Recognize the app by process, class, and title.
- Declare preferred grounding tiers and known-good selectors.
- Declare verification recipes and expected dialogs.
- Classify destructive actions so a future approval layer can gate them.
- Carry app-specific quirks, such as protected view, modal startup dialogs, or
  slow document open.

The Excel profile is the first concrete case. The generic fallback profile uses
the router above and relies on the caller's selectors.

## Stateless bridge now, daemon later

The current design is stateless on purpose. Every call starts PowerShell, imports
the dispatcher and adapters, resolves the window handle, performs one action, and
exits. This has real costs: process startup and module import dominate short calls,
COM servers are created and torn down, and there is no event stream.

It also has real benefits: no long-lived privileged process, no stale session
state to reason about, easy crash recovery, and a simple security story. A caller
can kill a hung invocation without leaving a daemon behind.

A future persistent daemon would keep UIA and COM objects warm, cache window
handles, subscribe to UIA events, support cancellation, and stream screenshots.
The JSON envelope should stay the same; only the transport changes (for example,
a named pipe carrying the same action and payload objects). Requirements before
that happens:

- A clear lifecycle and idle timeout.
- Session isolation per caller.
- Leases for windows so two callers do not fight over the desktop.
- A cancellation and timeout policy for UIA and COM calls.
- An audit trail and approval hook.

The protocol already anticipates this: handle resolution is per call and the
response envelope is transport-neutral.

## Safety and approval

This draft has no policy engine. It is a privileged bridge running as the signed-in
user, with the same access as that user. The architecture should make a future
policy layer easy to add:

- Capability classes: observe (list, snapshot, screenshot), mutate (invoke, set,
  click, keys), destructive (save, close, overwrite), external (clipboard, file
  paths, network-facing Office links).
- Allowlists: process names, window titles, workbook paths, and output directories.
- Approval: bind consent to the exact action, target, and payload; expire it; never
  grant a blanket "allow all saves".
- Isolation: a disposable VM, a test user, or a separate desktop. Picture-in-picture
  and virtual-desktop isolation are roadmap items, not current guarantees.
- Redaction: screenshots and clipboard reads can contain secrets. A production
  policy should mask or deny them by default.
- Audit: append one JSON record per action with timestamp, action, redacted payload,
  target identity, result, and any artifact path.

Until those exist, the only safe approval mechanism is the caller's code and the
operator's judgment. See the safety section in [../README.md](../README.md).

## Failure modes

| Symptom | Likely cause | Draft mitigation |
| --- | --- | --- |
| `runtime_id` no longer resolves | Control recreated, screen changed, app reopened | Re-snapshot and re-select by `automation_id` or name plus control type |
| Snapshot is `truncated` | Depth or element budget too small for the window | Raise limits, scope to the window, or use a profile selector |
| Snapshot is empty or implausible | Custom-drawn UI, elevated window, or wrong process | Try window screenshot and vision; verify the target process |
| UIA call hangs | Application is busy or has a modal dialog | Use a timeout at the caller or daemon, re-snapshot, handle the dialog |
| Keys go to the wrong place | Focus changed or `focus: true` targeted a helper window | Verify foreground window, focus the exact handle, retry once, avoid global keys |
| Coordinate click misses | DPI scaling, window border, or moved window | Prefer UIA; use window-relative coordinates; re-read bounds before clicking |
| Excel opens in Protected View | File from the internet or an untrusted location | Unblock the file, use a trusted location, or open a clean copy |
| `excel_*` fails with a COM error | Excel is busy, a dialog is open, or the workbook name is ambiguous | Close dialogs, attach by exact name, retry on a disposable instance |
| WSL path is not found | Linux path passed to Windows | Convert with `wslpath -w`; escape backslashes in JSON |
| Screenshot is black or blank | Compositor or GPU surface does not support the capture path | Try `screen` mode; hardware-accelerated fallback is roadmap |
| Everything fails after a while | Session locked, disconnected, or on a different desktop | Run in an unlocked interactive session; do not automate secure desktops |
| Import or execution policy error | Relative path or restricted policy | Use an absolute Windows path and `-ExecutionPolicy Bypass` |

## Roadmap

The order is a draft; each phase should add tests before the next layer depends
on it.

1. Harden the bridge surface: `.ps1` entry point, UIA, screenshot, and Excel
   adapters; make every protocol action return the documented envelope.
2. Add smoke tests per action and a disposable-workbook Excel test.
3. Add app profiles, selector resolution, and verification recipes.
4. Add the persistent daemon with events, cancellation, and session leases.
5. Add policy, approvals, allowlists, redaction, and audit.
6. Add DOM/CDP routing and an explicit OCR/vision tier.
7. Publish a small benchmark of short desktop tasks, including failure and
   recovery rates, not just success counts.
