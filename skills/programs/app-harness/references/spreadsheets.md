# Spreadsheets

`cell-at` resolves a cell by one-based row and column and prints its content.
Pass `--grid` when the window exposes more than one grid. Use it instead of a
name selector when a workbook has several sheets or a virtualized grid, because
cell names repeat across sheets.

```bash
app-harness cell-at --window "Book1 - Sheets" --row 4 --column 2
app-harness cell-at --window "Book1 - Sheets" --row 2 --column 2 \
  --grid "pane[name='Sheet1'] > custom[name='Grid']"
```

Backend support differs: Windows reads the UIA grid and verifies the cell's
`GridItem` position; macOS walks `AXTable`/`AXGrid` rows and only verifies when
the app exposes `AXRowIndex`/`AXColumnIndex`; Linux uses AT-SPI `Collection` with
a bounded 5 000-cell fallback and may refuse a very large grid. The success
message names the sheet: `row 2, column 2 on 'Sheet1' (cell B2)`.

On Windows the UIA grid realizes only rows in view, so a cell far down a long
sheet answers `target_not_found`; keep the range on screen before addressing it.

## Spreadsheet helper

`spreadsheet(window, grid=None, app=None)` binds a workbook. `app` accepts a
recipe key or alias and is detected from the window when omitted.

```python
sheet = spreadsheet(window="Book1 - Sheets")
sheet.value(2, 2)                      # read B2
sheet.set_cell(2, 2, "Fibonacci")      # write B2
sheet.goto("A1:C3")                    # select a range
sheet.paste_tsv("A1", [["a", "b"], ["c", "d"]])
print(sheet.read_range("A1:B2"))       # row-major strings
sheet.activate_sheet("Sheet2")
print(sheet.sheet_names())
```

- `cell(row, column)` returns the raw `ActionResult`; `value(row, column)` is its
  text.
- `goto` and `select_range` drive the recipe's reference box; whole columns and
  rows (`A:C`, `1:3`) work for selection, not for `read_range`.
- `write_range(ref, rows)` is one TSV paste at the block's top-left cell;
  `paste_tsv` loads the clipboard and sends the recipe's paste chord.
- `set_cell` selects through the reference box and pastes from the clipboard,
  which avoids keystroke autocorrect and leaves no editor open; empty text
  clears the cell with Delete.
- `value()` normalizes two bridge quirks: an empty cell can read back as its own
  address (read as `""`), and clipboard text may arrive with a byte-order mark
  (stripped).
- `is_editing()` probes the recipe's editing indicators; `cancel_edit()` sends
  Escape.

`set_clipboard(text)` / `get_clipboard()` wrap the platform clipboard and raise
`clipboard_unavailable` when no tool exists. `paste_tsv(rows_or_text)` in the
script namespace pastes into the default window.

App-specific selectors, chords, and traps belong to the recipe registry: use
`help --list-apps` and `help --app <key>`.
