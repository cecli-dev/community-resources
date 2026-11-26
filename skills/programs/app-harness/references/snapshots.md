# Snapshot reference

A snapshot is a budgeted walk of the accessibility tree for one window.
`snapshot()` returns `.window` and `.elements`; each element exposes `id`,
`parent`, `depth`, `control_type`, `name`, `value`, `enabled`, `offscreen`,
`sensitive`, `bounds`, `center`, `path`, `automation_id`, `runtime_id`, and
`patterns`.

## Formats

| Format | Command | Use for |
|---|---|---|
| TOON (default) | `snapshot` | Reading the tree; every field an action needs |
| Tree | `snapshot --format lines` | Skimming shape and ids |
| JSON | `snapshot --json` | Exact parsing or passing payload between tools |

TOON keeps the lean record and renders geometry compactly:
`bounds="left,top,width,height"`, `center="x,y"`, or `null` when the backend
reports no bounds.

```text
elements[4]{id,parent,depth,control_type,name,value,enabled,offscreen,sensitive,bounds,center}:
  2,0,1,Button,Save,null,true,false,false,"0,720,96,30","48,735"
```

`--json` is the machine contract and keeps `runtime_id`, `automation_id`,
`role`, `patterns`, `bounds` (object), and `path`.

## Narrowing a snapshot

- `--max-elements` (200-400 is sensible) and `--max-depth` bound the walk.
- `--name`, `--role`, `--exclude-role` filter the rendered elements.
- `--actionable` prunes anonymous containers and reparents kept children, so ids
  and `parent` links change - re-snapshot before acting by `--id`.
- `--verbose` keeps the complete record in the chosen format.
- Role names are platform-specific (UIA `Button` vs AT-SPI `Section`). Prefer
  names when you need portability.

## Why a snapshot looks short

It can be cut by `--max-depth` / `--max-elements`, an ancestor whose children were
cut (`children_cut`), `--exclude-role`, render-time `--name` / `--role` filters,
`--actionable` pruning, or the Linux backend's time budget
(`CECLI_ATSPI_SNAPSHOT_MS`). Offscreen, collapsed, and lazily-built subtrees can
be missing until scrolled into view. Raise one limit at a time and re-snapshot
before concluding an element does not exist.

`truncated: true` with `truncated_by` (`depth`, `elements`, `children`) tells you
which limit fired.