# ePortfolio

An Omarchy/Quickshell plugin for dated portfolio entries:

- create or change a dated Markdown entry and open it in `omawrite`
- attach images and PDFs to the selected date
- edit cover details and the export file name in the Export tab
- export all entries and media as a paginated PDF from the bundled template

## Requirements

- Omarchy with Quickshell and Qt Quick Dialogs
- `omawrite` in `PATH` for opening entries
- `xdg-open` for opening the settings JSON
- `python3` with the packages in `scripts/requirements.txt` for PDF export

Install the export dependencies:

```bash
python3 -m pip install --user -r scripts/requirements.txt
```

## Usage

### New / Add

Open the bar widget. The `New / Add` tab keeps the day, month and year fields
(default: today). `Create & open` creates
`~/.local/state/eportfolio/entries/YYYY-MM-DD.md` if needed and opens it with
`omawrite`. Existing files are opened without truncation.

`Add media` opens the default system file chooser (Nautilus via
`xdg-desktop-portal-gtk`) and closes the plugin panel shortly after it opens.
Before the picker maps, the plugin installs a Hyprland window rule for its title
and portal class, so it spawns floating and centered at `875x600` from the first
frame instead of appearing tiled first. A post-map fallback still enforces the
same geometry if the rule cannot be applied. Selecting files reopens the plugin
panel and starts the copy; cancelling also reopens the panel. Selected files are
copied to:

```text
~/.local/state/eportfolio/media/YYYY-MM-DD/
```

The date is the one selected when the chooser is opened. Original file names
are kept. Images and PDFs are supported; other file types are rejected before
they are copied so a stray file cannot break the export.

### Export

The `Export` tab edits the cover data and output settings. Values are written
to `~/.local/state/eportfolio/settings.json` automatically when a field loses
focus or before an export starts.

Fields:

- name, school, year, class, subject
- export folder, default `~/Documents/`
- file name, default `ePortfolio-{date}.pdf`

Cover fields are optional: if they are left empty, the export still runs and
simply omits those values from the cover. `{date}` is replaced with the export
day as `YYYY-MM-DD`. If no `.pdf` suffix is present, it is added.

The exporter reads all `entries/YYYY-MM-DD.md` files and all media folders
from `~/.local/state/eportfolio/`. Dates are sorted ascending. For each date the
text pages come first, then that date's media pages. Media from a date without
a Markdown entry is still exported.

Text pages carry `DD.MM.YYYY` on every page. If a day needs more than one text
page, the header becomes `DD.MM.YYYY (current/total)`. Media pages use
`Media DD.MM.YYYY (current/total)`; the counter is omitted when there is only
one page. A selected PDF contributes one output page per source page.

The template is the bundled three-page A4 file `ePortfolioTemplate.pdf`. Page 1
is the cover; page 2 is used as the background for text and media pages. The
third page is currently unused. The cover title is part of the template, so no
fallback title is drawn.

Cover text is fitted and ellipsized inside the available boundary. Entry text
uses a fixed content box that extends low on the page. Media is scaled to fit a
centered content box with equal left/right spacing and does not cross the gold
decorations.

### Settings JSON

The gear icon opens the user settings. These values are also the persisted
state of the Export tab:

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
  "destination": "~/Documents/",
  "filename": "ePortfolio-{date}.pdf"
}
```

`conf/settings.json` in the plugin directory is only the default copied to the
state directory on first use. The `cover` object is not legacy profile data; it
is where the Export tab stores its cover fields. `destination` is expanded
with `~`; if it is missing or not writable, the exporter falls back to
`~/Documents/`.

### Fonts

Barlow Condensed (Regular/Bold) and Outfit (Regular/Bold) are bundled in
`fonts/`, including their OFL licenses. PDF export is fully offline and needs no
font ZIP, download or manual extraction. The exporter still accepts matching
fonts from a ZIP in the plugin root or `fonts/`, from `~/Downloads`, or from
system font directories. Helvetica is used as a fallback.

All layout coordinates, sizes, colours, boundaries and media settings live in
`PDF_CONFIG` in `scripts/export_pdf.py`.

## Data storage

```text
~/.local/state/eportfolio/
├── settings.json
├── entries/
│   └── YYYY-MM-DD.md
└── media/
    └── YYYY-MM-DD/
        ├── image.png
        └── slides.pdf
```

Only Markdown files whose name is a valid ISO date are exported. Media folders
whose name is not a valid ISO date are ignored.

On startup the service moves root-level dated Markdown files into `entries/`
and archives state from older plugin versions. Legacy `profile.json`,
`schedule.json`, `config.json`, `subjects.json`, `export.html`, `days/`,
`journal/` and `attachments/` are moved to
`~/.local/state/eportfolio-legacy-<timestamp>/`. Cover values from
`profile.json` are copied into empty `cover` fields in `settings.json` first.
Legacy `days/` and `journal/` JSON is archived, not converted. Nothing is
deleted automatically.

## Testing

Container checks (unit, syntax, manifest/QML contracts, smart quotes, QML lint):

```bash
bash tests/run-container-tests.sh
```

Host checks additionally run the Python PDF and state migration tests:

```bash
bash tests/run-host-tests.sh
```

Manual checks still needed:

- `omawrite` opens or creates the selected date's file.
- The Qt file chooser opens with multi-selection and copies files into the
  matching date folder.
- The Export tab saves cover fields, destination and file name.
- Short, multiline and long entries export with headers and counters.
- Media pages follow the correct date's text pages and stay inside the gold
  boundary.
- PDF media contributes all source pages; images scale without overflow.
- Panel/bar layout, focus and the file chooser work in a real Quickshell session.

## Known limitations

- The container has no Quickshell runtime or `omawrite`; UI and file-chooser
  behavior remain host-only checks.
- No italic Outfit file is bundled; the date header uses Outfit Bold plus a
  synthetic skew.
- PDF media pages are merged as vector pages. Images are embedded through
  ReportLab/Pillow. Unsupported media formats are rejected before copying.
- PDF export requires `python3` with ReportLab, pypdf and Pillow installed.

## License

MIT
