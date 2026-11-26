# Dialogs

A modal dialog is its own top-level window. `windows()` marks it with
`dialog: true`, and a blocked parent answers `input_blocked` with the dialog
titles in the message and in `details.dialogs`.

```bash
app-harness windows --json     # dialog: true marks dialog windows
app-harness dialogs --json     # dialog windows only
```

```python
for dialog in dialogs():
    print(dialog.title, dialog.class_name)

accept_dialog()                          # accept the foreground dialog
cancel_dialog("Save As")                 # cancel by title fragment
accept_dialog("Save As", button="Save")  # exact button label
dismiss_dialogs()                        # cancel every open dialog
```

`dialogs()` prefers the bridge's `/api/app/dialogs` route and falls back to
filtering `windows()` when the route is missing.

Keystrokes to a blocked window fail with `input_blocked` and name the open
dialogs, so a script that sends keys should check for dialogs first and dismiss
them before continuing. Re-check `dialogs()` after acting: some apps open a
second dialog (an import or format prompt is the common one).
