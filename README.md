# ePortfolio

An Omarchy bar plugin for dated portfolio entries. It creates or opens daily
Markdown files, attaches images and PDFs to a selected date, stores cover
details, and exports everything as a paginated PDF using a bundled template.

## Preview

![New / Add tab](preview.png)

![Export tab](preview-export.png)

## Install

Install the plugin from the public repository and enable it:

```sh
omarchy plugin add https://github.com/EchoGrav/eportfolio.git --enable
```

Install the PDF dependencies inside the installed plugin directory:

```sh
PLUGIN_DIR="$HOME/.config/omarchy/plugins/io.github.echograv.eportfolio"
python3 -m pip install --user -r "$PLUGIN_DIR/scripts/requirements.txt"
```

Place the widget in the bar if it is not shown automatically:

```sh
omarchy bar move io.github.echograv.eportfolio --section right
```

After a manual file copy, discover the plugin again:

```sh
omarchy-shell shell rescanPlugins
```

## Usage

Click the ePortfolio icon to open the panel. The panel has two tabs.

### New / Add

The date fields default to today. `Create & open` creates
`~/.local/state/eportfolio/entries/YYYY-MM-DD.md` if it does not exist and
opens it with `omawrite`. Existing files are opened without truncation.

`Add media` opens the native system file chooser with multi-selection. Selected
images and PDFs are copied to:

```text
~/.local/state/eportfolio/media/YYYY-MM-DD/
```

The date used is the one selected when the chooser was opened. Original file
names are preserved. Unsupported file types are rejected before copying.

Before the chooser maps, the plugin installs a Hyprland window rule for the
picker title and portal class, so it opens floating and centered at `875x600`
from the first frame. A post-map fallback enforces the same geometry if the
pre-map rule cannot be applied. After accepting or cancelling, the ePortfolio
panel reopens on the previous tab and date.

### Export

The `Export` tab edits the cover fields and output settings:

- name, school, year, class, subject
- export folder, default `~/Documents/`
- file name, default `ePortfolio-{date}.pdf`

Cover fields are optional. Empty fields are omitted from the rendered cover.
`{date}` is replaced with the export day as `YYYY-MM-DD`; `.pdf` is appended if
the name has no PDF suffix.

The exporter reads every valid `entries/YYYY-MM-DD.md` file and every valid
media date folder. Dates are sorted ascending. Text pages come first for each
date, followed by that date's media pages. A date with media but no Markdown
entry is still exported.

Text pages show `DD.MM.YYYY`; continuation pages add `(current/total)`. Media
pages show `Media DD.MM.YYYY (current/total)` with the counter omitted for a
single page. A selected PDF contributes one output page per source page.

The bundled `ePortfolioTemplate.pdf` supplies the cover and the background for
text and media pages. Fonts are bundled in `fonts/` (Barlow Condensed and
Outfit, with OFL licenses), so export works offline. The exporter still accepts
matching fonts from a ZIP or system font directories, and falls back to
Helvetica.

## Dependencies

- Omarchy 4.5 / 4.6+ with Quickshell and Qt Quick Dialogs
- `omawrite` for creating and opening entries
- `xdg-open` for opening the settings JSON
- Python 3.10+ with `reportlab>=4.0`, `pypdf>=4.0` and `pillow>=10.0`
- A desktop file chooser, normally `xdg-desktop-portal-gtk` on Omarchy
- Hyprland for the pre-map picker window rule; the plugin still has a post-map
  geometry fallback

## Configure

The plugin stores user settings in:

```text
~/.local/state/eportfolio/settings.json
```

The settings format is:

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

`conf/settings.json` in the plugin directory is only the initial default copied
to the state directory on first use. `destination` is expanded with `~`; if it
is missing or not writable, export falls back to `~/Documents/`.

Move the bar widget with:

```sh
omarchy bar move io.github.echograv.eportfolio --section right
```

Valid sections are `left`, `centerBegin`, `center`, `centerEnd`, `tray` and
`right`. The plugin also supports vertical and transparent bars; it uses the
host bar foreground instead of a fixed color and sizes the icon for both bar
orientations.

## Data storage

```text
~/.local/state/eportfolio/
├── settings.json
├── entries/
│   └── YYYY-MM-DD.md
└── media/
    └── YYYY-MM-DD/
        ├── image.png
        └── document.pdf
```

Only Markdown files with a valid ISO date name are exported. Media folders
whose names are not valid ISO dates are ignored.

On startup the service moves root-level dated Markdown files into `entries/`.
State from older plugin versions is archived to
`~/.local/state/eportfolio-legacy-<timestamp>/`. Legacy `profile.json`,
`schedule.json`, `config.json`, `subjects.json`, `export.html`, `days/`,
`journal/` and `attachments/` are archived, not converted. Cover values from
`profile.json` are copied into empty `cover` fields before archiving. Nothing is
deleted automatically.

## Remove

Remove the plugin:

```sh
omarchy plugin remove io.github.echograv.eportfolio
```

The data directory is intentionally kept. Remove it separately if the entries,
media and settings are no longer needed:

```sh
rm -rf "$HOME/.local/state/eportfolio"
```

Back up the directory first if the portfolio must be preserved.

## Compatibility

This release targets Omarchy 4.5 / 4.6+ and Qt 6.12:

- `qs.Commons` is imported as `Commons`, and every color reference uses
  `Commons.Color.*`. This avoids Qt 6.12's `QtQuick.Color` shadowing bare
  `Color`.
- The panel and bar widget use `root.barForeground` /
  `bar.barForeground` so transparent bars and themes work.
- The bar widget reads `root.vertical` and `root.barSize`; horizontal and
  vertical bars use the correct implicit width and height.
- The manifest uses only supported kinds and the valid `right` default section.

## Known limitations

- PDF export requires the Python packages listed in
  `scripts/requirements.txt`.
- Bundled Outfit has no italic file; date headers use Outfit Bold with a
  synthetic skew.
- PDF media pages are merged as vector pages. Images are embedded through
  ReportLab/Pillow. Unsupported media formats are rejected before copying.

## License

MIT. See `LICENSE`.
