# CSV Table for Lite XL

Open CSV and TSV files as a grid of editable cells in Lite XL. The grid and the
text tab share the same document, including its undo history and unsaved changes.
Each column keeps the same color across rows and in both views.

## Install

Copy the entire **plugins/csv_table** directory into your Lite XL user
configuration's **plugins** directory, then restart Lite XL. The usual location
on Windows, macOS, and Linux is **~/.config/lite-xl/plugins/**. The final path
should end in **plugins/csv_table/init.lua**.

Requires Lite XL 2.1 with plugin API version 3.

## Use

1. Open a **.csv** or **.tsv** file normally.
2. Click **Ver tabla** (View table) at the left of the status bar. Click
   **Ver texto** (View text) to return to the file. The command palette also
   offers **CSV: Open Table** and **CSV: Open Source**.
3. Click a cell or select it with the arrow keys. Double-click it, or press
   **Enter** or **F2**, to edit. Press **Enter** to apply the edit or **Esc** to cancel.
4. Save and undo with the usual editor shortcuts.

The plugin detects comma, semicolon, and tab separators. Use **CSV: Set
Separator** to choose one manually. **CSV: Open Source** takes you to the text
tab for structural edits such as inserting rows or columns.

Quoted cells can contain separators, escaped quotes, and line breaks. In the
cell prompt, type **\n** for a newline, **\t** for a tab, and **\\** for a
literal backslash. Long values are clipped in the grid and shown in the prompt.

## License

MIT. See [LICENSE](LICENSE).
