# Driving Windows apps from WSL

Accessibility trees are per-OS: a bridge inside WSL cannot see Windows windows,
and WSL's default NAT networking cannot reach a bridge listening on Windows
loopback. Forward the CLI instead:

```bash
app-harness --host windows --window "Untitled - Notepad" - <<'PY'
print(windows())
PY
app-harness --interop snapshot --window "Book1 - Sheets" --json
```

`--interop` and `--host windows` are equivalent. The invocation re-runs under a
Windows Python that can import `cecli`, preserving stdout, stderr, and the exit
code. The child gets `CECLI_INTEROP_CHILD=1`, so it never forwards again.

Interpreter lookup order:

1. `CECLI_WINDOWS_PYTHON` (path to a Windows `python.exe`).
2. `.venv`/`venv`/`env` under the project and under the Windows user profile
   (`%USERPROFILE%`, `/mnt/c/Users/<user>`), including one level of nested
   project venvs and `AppData/Local/Programs/Python/*`.
3. `python.exe` on `PATH`.
4. `Get-Command python.exe` and `where.exe python.exe`.

Every candidate must import `cecli.helpers.app_harness.cli`, so a stray Python without
the package is skipped. `interop_failed` means no candidate qualified. Forwarding
only applies inside WSL; elsewhere the flags are ignored and the local bridge is
used.

## Manual PowerShell fallback

Use this when no Windows Python has `cecli`:

```bash
cat <<'PY' | powershell.exe -NoProfile -Command '& "$env:LOCALAPPDATA\Programs\ce-underscore\ce-underscore.exe" app-harness --window "Untitled - Notepad" -'
snap = snapshot()
for element in snap.elements:
    if element.name == "Text Editor":
        print(element.path, element.value)
PY
```

- The call operator `&` is required for a quoted executable path.
- Keep the script ASCII-only; Windows PowerShell's stdin decoding is not UTF-8.
- Append `; echo $LASTEXITCODE` to read the child exit code.
- Start the Windows bridge first (`ce-underscore --ensure-bridge`) and target an
  app in the same Windows session.
- `activate` raises the window; `keys` and `scroll` need that focus. Screenshots
  work on the Windows backend.

## Other transports

| Option | Setup | Notes |
|---|---|---|
| Interop (default) | none | One Windows process per call |
| Mirrored networking | `wsl --manage <distro> --set-networking-mode mirrored` (Windows 11 22H2+, admin) | Windows loopback becomes reachable, so a WSL-side CLI can talk to the bridge directly |
| vsock / Hyper-V socket | service-GUID registration on Windows plus an `AF_HYPERV` listener | Bypasses NAT; needs server code, so not shipped |
