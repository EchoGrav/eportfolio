# ePortfolio

An Omarchy bar plugin for dated portfolio entries. It creates or opens daily
Markdown files, adds a configurable primary/secondary tag checklist, attaches
images and PDFs to a selected date, stores cover details, and exports everything
as a paginated PDF with a linked table of contents using a bundled template.

## Preview

![New / Add tab](preview.png)

![Export tab](preview-export.png)

## Install

### Requirements

ePortfolio runs inside the Omarchy Quickshell session. Versions below are the
current Arch/Omarchy package versions at the time of writing.

| Dependency | Exact version / package | Preinstalled in Omarchy? | Needed for |
| --- | --- | --- | --- |
| Omarchy | 4.5 or 4.6+ | Yes, host system | Plugin API, `qs.Commons`, `qs.Ui`, `omarchy` CLI |
| Qt | `6.12.1` (`qt6-base 6.12.1-1`, `qt6-declarative 6.12.1-1`) | Yes | Qt Quick, layouts and dialogs |
| Quickshell | `0.3.2-1` (`quickshell`) | Yes | `Quickshell`, `Quickshell.Io`, `Quickshell.Hyprland` |
| Hyprland | `0.57.2-2` (`hyprland`), including `hyprctl` | Yes | Floating/centered media picker |
| omawrite | `omawrite` | Yes | Create and open Markdown entries |
| xdg-utils | `1.2.1-2`, including `xdg-open` | Yes, via `chromium` | Open the settings JSON |
| xdg-desktop-portal | `1.22.1-2` | Yes | Portal service for the file chooser |
| xdg-desktop-portal-gtk | `1.15.3-2` | Yes | Native media file chooser |
| POSIX shell + coreutils | `sh`, `cp`, `mkdir`, `touch`, `test` | Yes, via `base` | State, entry and media handling |
| Python | `3.14.10-1` | Yes, via `python-gobject` | PDF export and state migration |
| pip | `26.2.2-1` | No, only for the optional pip install | Install the pinned PDF packages |
| ReportLab | `5.1.2-1` | No, install manually | PDF layout, fonts and page merging |
| pypdf | `7.2.0-1` | No, install manually | Read and merge existing PDFs |
| Pillow | `13.0.0-1` | No, install manually | Image decoding and PDF embedding |
| charset-normalizer | `3.5.1-1` | No, installed automatically with ReportLab | Transitive ReportLab dependency |

All required runtime system packages in the table are preinstalled. The only
required manual additions are the three PDF Python packages:

```sh
sudo pacman -S --needed python-reportlab python-pypdf python-pillow
```

`python-charset-normalizer` is installed automatically as a dependency of
ReportLab. Pillow must include JPEG, PNG, WebP, GIF, BMP and TIFF codecs; Arch's
`python-pillow` package includes them, and `libwebp` is already present through
Chromium.

Install the plugin from the public repository and enable it:

```sh
omarchy plugin add https://github.com/EchoGrav/eportfolio.git --enable
```

If you prefer pip over the Arch packages instead, install pip and the pinned
requirements:

```sh
sudo pacman -S --needed python-pip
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
opens it with `omawrite`. New files start with a large date heading, the
configured tag checklist and a separator:

```markdown
# 07.12.2026

## Tags

### Primary
- [x] School
- [ ] Projects

### Secondary
- [ ] Reflection
- [ ] Research

---

Today I worked on ...
```

Mark a tag with `[x]` to assign it to the entry. Existing entries keep their
content; opening them adds the date heading, missing tag checkboxes and the
separator if needed. Checked tags are preserved, unchecked tags removed from the
configuration are dropped, and newly configured tags are appended the next time
the entry is opened. The tag button next to the settings icon opens
`~/.local/state/eportfolio/tags.json` in the system editor. Tags are grouped in
`primary` (topic) and `secondary` (content) lists.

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

`Write Final Review` creates `entries/final-review.md` if needed and opens it
with `omawrite`. Its content is appended after all dated entries when exporting.

The exporter reads every valid `entries/YYYY-MM-DD.md` file and every valid
media date folder. Dates are sorted ascending. Text pages come first for each
date, followed by that date's media pages. A date with media but no Markdown
entry is still exported.

After the cover, a `Contents` page lists every exported date with its page
number and a clickable internal link. Entries are grouped by configured primary
tags first, then by secondary tags; an entry with multiple checked tags appears
under each group. Entries without a configured tag are listed under `Other
entries`, and the final review is listed last. Every PDF page, including the
cover and contents pages, has a page number at the bottom.

Text pages show `DD.MM.YYYY`; continuation pages add `(current/total)`. Media
pages show `Media DD.MM.YYYY (current/total)` with the counter omitted for a
single page. A selected PDF contributes one output page per source page.

The bundled `ePortfolioTemplate.pdf` supplies the cover and the background for
text and media pages. Fonts are bundled in `fonts/` (Barlow Condensed and
Outfit, with OFL licenses), so export works offline. The exporter still accepts
matching fonts from a ZIP or system font directories, and falls back to
Helvetica.

## Dependencies

All required packages, exact tested versions and installation commands are
listed under [Requirements](#requirements).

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

Tags are stored in:

```text
~/.local/state/eportfolio/tags.json
```

The format has separate primary (topic) and secondary (content) lists:

```json
{
  "schemaVersion": 1,
  "_help": "Copy tags from _examples into primary or secondary to activate them.",
  "primary": [],
  "secondary": [],
  "_examples": {
    "primary": [
      "School",
      "Projects"
    ],
    "secondary": [
      "Reflection",
      "Research"
    ]
  }
}
```

JSON has no comment syntax. The `_examples` object is ignored and documents the
previous default tags; only labels in `primary` and `secondary` are active. The
initial `conf/tags.json` therefore ships with empty active lists and commented
examples, so new entries contain no checklist until tags are configured. An
unchanged 0.14.0 default tags file is upgraded once to this example-only
default. Edit the state file with the tag button in the panel; new tags are
added to entry checklists the next time an entry is opened.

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
├── tags.json
├── entries/
│   ├── YYYY-MM-DD.md
│   └── final-review.md
└── media/
    └── YYYY-MM-DD/
        ├── image.png
        └── document.pdf
```

The state tree and migration archives are owner-only: directories use `0700`
and files use `0600`. Existing state is tightened on startup. Symlinked state,
entries, media, settings, tags or final-review paths and symlinked entry/media
write targets are rejected. PDF export writes to a unique private staging file
in the destination directory and atomically replaces the target.

Only Markdown files with a valid ISO date name plus `entries/final-review.md`
are exported. Media folders whose names are not valid ISO dates are ignored.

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
- The final review file name is fixed as `entries/final-review.md`.
- PDF media pages are merged as vector pages. Images are embedded through
  ReportLab/Pillow. Unsupported media formats are rejected before copying.

## License

MIT. See `LICENSE`.
