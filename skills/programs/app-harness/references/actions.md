# Action reference

Every action returns an `ActionResult` with:

- `delivered` - input was sent.
- `verified` - the bridge confirmed the effect.
- `outcome` - `accessibility`, `pointer`, `keystroke`, or `none` is the path that
  actually fired.
- `message`, `value`, `element` - diagnostics and any read-back.

`delivered` without `verified` is normal for semantic and pointer actions
(`outcome: accessibility` / `outcome: pointer`); confirm with a fresh read.

## Choosing an action

| Goal | Verb | Notes |
|---|---|---|
| Press a button, menu item, or link | `invoke` | Preferred. No focus or coordinates needed. |
| Any element, ambiguity-safe | `invoke --selector "..."` | Waits, re-resolves, refuses ambiguity. |
| Write a text field | `set_value` | Fastest, does not steal focus. |
| Type where `set_value` is refused | `focus` then `keys` | Real keystroke path. |
| Keyboard shortcut | `keys` | e.g. `--keys "^s"` to save. |
| Click a control without `invoke` | `click --name ...` | Semantic activation. |
| Click at the element centre | `click --at center` | Pointer event at the snapshot `center`. |
| Double-click / right-click / hover | `double_click`, `right_click`, `hover` | Semantic where the backend supports it; `--at center` forces a pointer. |
| Drag | `drag --x N --y M --to-x N --to-y M` | Press, move, release. Optional `--duration-ms`, `--to-name`. |
| Select | `select --name ...` | Selection pattern; `unsupported` names the coordinate fallback. |
| Type text anywhere | `type_text` / `type-text` | Value write, then literal keys, then clipboard paste. |
| Click a point (last resort) | `click --x N --y M` | Screen space, only when the tree lacks the control. |
| Scroll | `scroll --direction down` | Optional `--amount`. |
| Bring an offscreen control in view | `scroll_into_view` | Uses the backend's scroll-into-view pattern when present. |
| Scroll to an absolute position | `scroll_to` / `scroll-to` | `--horizontal-percent` and/or `--vertical-percent`, 0-100. Verified where the backend can read the position back. |

Prefer `invoke` over `click`, and `set_value` over typing.

## Text entry

`type_text(text, target=None, replace=True, commit=False)` is the cross-platform
route. It tries a direct value write first, then `focus` + select-all + literal
keys, then a clipboard paste for text that cannot be encoded safely.
`edit_text(text, target=None)` is the same with `replace=True` and no commit, so
send Enter yourself when the field needs it.

`keys` with a target only *validates* that element (enabled, not a password field)
and then sends to the window's focused control. To land text in a specific field,
`focus` it first or use `set_value`.

## Pointer actions

An element click is a semantic activation (UIA Invoke, AT-SPI action, `AXPress`)
unless you force a pointer: `at="center"` clicks the element's `center`
coordinate, while explicit `x`/`y` is screen space. The same rules apply to
double-click, right-click, and hover. `button` accepts `left`, `right`, `middle`;
`count` repeats the click.

## Key specification

- Braces: `{ENTER}`, `{TAB}`, `{ESC}`, `{F5}`, `{PGDN}`, `{BACKSPACE}`.
- Modifiers: `^` ctrl, `!` alt, `+` shift, `~` meta (`^s`, `+{TAB}`).
- Brace punctuation that would start a modifier run: `{+}`, `{!}`, `{^}`, `{~}`.
- A lone key name is sent as that key; everything else is typed literally.

## One-shot verbs

`click`, `double-click`, `right-click`, `hover`, `drag`, `select`, `type-text`,
`dialogs`, `invoke`, `set-value`, `get-value`, `focus`, `keys`, `scroll`,
`scroll-to`, and `activate` exist as subcommands but are hidden from top-level
`--help`. Use them
for a single call; use a script for a sequence. `app-harness <verb> --help`
lists the flags.
