# ePortfolio (minimal)

A deliberately small Omarchy/Quickshell plugin:

- create a dated Markdown entry and open it in `omawrite`
- edit the cover data in a plain JSON settings file
- export all dated entries as a PDF built on the bundled two-page template

Everything else from the earlier lesson-journal prototype (schedule, reminders,
attachments, reflection, history, tabs) has been removed.

## Requirements

- Omarchy with Quickshell
- `omawrite` in `PATH` for opening entries
- `xdg-open` for the settings editor
- `python3` with the packages in `scripts/requirements.txt` for PDF export

Install the export dependencies:

```bash
python3 -m pip install --user -r scripts/requirements.txt
```

## Usage

### New entry

Open the bar widget and pick day, month and year. The default is today.
Click **Create & open**. The plugin:

1. creates `~/.local/state/eportfolio/YYYY-MM-DD.md` if needed,
2. opens it with `omawrite`,
3. closes the panel.

Existing files are opened without truncation.

### Settings

Click the gear icon. The default editor opens `conf/settings.json` in the
plugin directory. The file contains:

```json
{
  "schemaVersion": 1,
  "cover": {
    "name": "",
    "school": "",
    "year": "",
    "class": "",
    "subject": ""
  },
  "destination": "~/Documents/"
}
```

`cover.name`, `cover.year`, `cover.class` and `cover.subject` are drawn on the
PDF cover. `school` is reserved for a later layout change. `destination` is
expanded with `~`; if it is missing or not writable, the exporter falls back to
`~/Documents/`.

### PDF export

Click the export icon. The exporter reads all `YYYY-MM-DD.md` files from
`~/.local/state/eportfolio/`, sorts them by filename and writes:

```text
<destination>/ePortfolio-YYYY-MM-DD.pdf
```

The cover uses template page 1. The subject is centred below the template
title; name, year and class are separate lines in the lower-left area. All PDF
text uses `#a2792a`. The cover uses Barlow Condensed; entries and dates use
Outfit. Dates are rendered once per entry as `DD.MM.YYYY` in bold italic and
the body is wrapped inside the fixed content box.

The cover title is already part of the template, so the exporter only draws a
fallback title when the template does not contain one.

### Fonts

Barlow Condensed (Regular/Bold) and Outfit (Regular/Bold) are bundled in the
plugin's `fonts/` directory, including their OFL licenses. PDF export is fully
offline and needs no font ZIP, download or manual extraction.

As an optional override, the exporter still accepts Barlow/Outfit fonts from a
ZIP in the plugin root or `fonts/`, from `~/Downloads`, or from system font
directories. If no matching font is found, Helvetica is used as a fallback.

All layout coordinates, sizes, colours and font weights live in `PDF_CONFIG` in
`scripts/export_pdf.py`.

## Data storage

```text
~/.local/state/eportfolio/
├── YYYY-MM-DD.md
└── ...
```

Only Markdown files whose name is a valid ISO date are exported. Other files
are ignored.

## Testing

Container checks (unit, syntax, manifest/QML contracts, smart quotes, QML lint):

```bash
command bash tests/run-container-tests.sh
```

Host checks additionally run the Python PDF integration tests:

```bash
command bash tests/run-host-tests.sh
```

The PDF tests use temporary directories and a temporary output path, so they do
not touch the real portfolio. Manual checks still needed:

- `omawrite` opens the selected date's file.
- The settings icon opens `conf/settings.json` in the default editor.
- A short, a multiline and a long entry export correctly (cover, date, text box,
  continuation pages, UTF-8 characters).
- Each entry appears once and the date appears exactly once on its first page.
- An invalid `destination` falls back to `~/Documents/`.
- Panel/bar layout and focus in a real Quickshell session.

## Known limitations

- The bundled Outfit ZIP has no italic file; the date is rendered with Outfit
  Bold plus a synthetic skew.
- The exporter uses the template's existing background and title; it does not
  redraw the decorative bars.
- `school` is stored but not yet placed on the cover.
- PDF export still requires `python3` with ReportLab and pypdf installed.

## License

MIT
