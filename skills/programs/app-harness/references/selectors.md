# Selector reference

Selectors are Playwright-flavoured and evaluated against the latest snapshot:

```text
button[name='Save']
edit[name*='Formula']
table_cell[name='B4']:nth(2)
pane[name='Sheet1'] > custom[name='Grid']
button:enabled, menuitem:visible
```

Supported pieces: a role (or `*`), `[name]`, `[value]`, `[role]` with `=`, `*=`,
`^=`, `$=`, the state filters `[enabled=true|false]`, `[sensitive=true|false]`,
`[offscreen=true|false]` (`:enabled`, `:visible` shorthand), `:nth(n)` (1-based),
`>` for a child, a space for a descendant, `,` for alternation.

## Naming an element on an action

`--selector` is preferred: it waits for a match and refuses ambiguity, listing
candidates. Without it the bridge tries `--id`, `--runtime-id`,
`--automation-id`, then `--name` (optionally narrowed by `--role`) and acts on
the first match.

- `--path "Frame[Graph view]/Panel/Section[Open quick switcher]"` survives new
  runs; the bridge verifies it and fails `stale_target` on a mismatch.
- `--id` is valid only for the snapshot that produced it.
- `--automation-id`, or `--name` plus `--role`, is the portable choice when names
  repeat.

## Finding and waiting

```python
matches = find("button[name='Save']")          # list of elements
print(matches[0].selector(), matches[0].target())

save = wait_for("button[name='Save']", enabled=True, visible=True)
save.click()
```

`locator(selector)` is the single-element handle; it re-resolves before every
action, so it cannot act on a stale element. `.nth(n)` is 1-based and
`.pick(predicate)` returns the first match the predicate accepts.

A selector that never matches raises `not_found`; one that matches but never
reaches the requested state raises `timeout`.

## When a selector misses

`target_not_found` may name the closest elements:
`error: ... (near: Button "Save" (id12), Button "Save As")`. Use those names for
the next selector instead of guessing. If the tree looks short, read
`references/snapshots.md` before assuming the control does not exist.

`element.selector()` prints the most stable selector the bridge can build for an
element (`[automation_id="..."]`, a path chain, or role plus name), which is the
fastest way to move from a one-off exploration to a repeatable script.