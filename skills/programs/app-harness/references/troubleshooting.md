# Troubleshooting

## Exit codes

| Code | Meaning | Next step |
|---|---|---|
| 0 | Success | Continue |
| 1 | Internal error | Re-run once; if it repeats, stop and report |
| 2 | Refused | Read the error kind; do not force it |
| 3 | Delivered but unverified (`uncertain`) | Observe before any retry |
| 4 | Bridge unavailable / version mismatch | Start the bridge or fix the install |

## Recovery playbook

| Signal | Meaning | Next step |
|---|---|---|
| `bridge_unavailable` | No bridge | `--ensure-bridge`, then re-run |
| `version_mismatch` | CLI and bridge differ | Install both from the same release |
| HTTP 401 | Bad token | Let the CLI read `bridge.json`; never hardcode one |
| `target_not_found` | Selector missed | Re-snapshot; check `name`/`role`; try the `near:` hints |
| `stale_target` | `--id` from an older snapshot | Re-snapshot, or switch to `--name`/`--role`/`--selector` |
| `input_blocked` | Disabled, elevated, sensitive, or a dialog is open | Run `dialogs()`, dismiss, then retry |
| `input_blocked` on `keys`/`scroll` | Window not focused under X11 (seat-global input) | Bring it to the front; WSLg focus is compositor-owned |
| `capture_excluded` | Window blocks screenshots | Fall back to tree reads |
| `no_permission` | OS automation permission missing | Grant it; check `doctor` |
| empty snapshot | Tree still building, or the window is minimized | Retry; restore the window |
| `uncertain` | Timed out | Observe (`get_value`, `snapshot`, `screenshot`); never retry blindly |
| `unsupported` on `screenshot` | Backend has no pixel capture (Linux AT-SPI) | Read the tree |
| `interop_failed` | Windows forwarding requested but no usable Windows Python | Install cecli for Windows Python, or set `CECLI_WINDOWS_PYTHON` |
| `clipboard_unavailable` | No `clip.exe`, `wl-copy`, `xclip`, `xsel`, or `pbcopy` | Install one; `set_value` still works |
| `sheet_not_found` | Sheet tab name did not match | Check `sheet_names()` and use the exact name |
| `unsupported_feature` / `unsupported_range` | Recipe lacks the selector, or the range is open-ended | Select the range in the app; read a bounded block |

## Input focus on Linux and WSLg

`keys` and `scroll` inject through XTEST, which is seat-global: input lands on
whatever window holds focus. `activate` raises the X surface, but a Wayland
compositor (WSLg) gives focus only to its active window, so a background window
cannot be focused from X11.

- `input_blocked` with `no X11 window has input focus` (or `input focus is on
  0x...`) means exactly that. Bring the window to the front and retry.
- `focus` on an element raises its window first and retries once; if the app
  still refuses, click the element bounds with `--x/--y`.
- On Windows the UIA bridge focuses through UI Automation and has no such
  restriction.
