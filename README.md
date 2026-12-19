# ePortfolio

An Omarchy bar plugin for dated portfolio entries. It creates or opens daily
Markdown files, combines all entries into one editable Markdown file, adds a
configurable topics/additional-details checklist, attaches images and PDFs to a
selected date, stores cover details, and exports everything as a paginated PDF
with a linked table of contents using a bundled template.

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
| omawrite | `omawrite` | Yes | Default Markdown editor (or select another editor) |
| xdg-utils | `1.2.1-2`, including `xdg-open` | Yes, via `chromium` | Open the settings JSON |
| xdg-desktop-portal | `1.22.1-2` | Yes | Portal service for the file chooser |
| xdg-desktop-portal-gtk | `1.15.3-2` | Yes | Native media file chooser |
| POSIX shell + coreutils | `sh`, `cp`, `mkdir`, `touch`, `test` | Yes, via `base` | State, entry and media handling |
| Python | `3.14.10-1` | Yes, via `python-gobject` | PDF export, portfolio stats, state migration and combined-entry sync |
| pip | `26.2.2-1` | No, only for the optional pip install | Install the pinned PDF packages |
| ReportLab | `5.1.2-1` | No, offered in the panel | PDF layout, fonts, portfolio stats and page merging |
| pypdf | `7.2.0-1` | No, offered in the panel | Read, count and merge existing PDFs |
| Pillow | `13.0.0-1` | No, offered in the panel | Image decoding, PDF embedding and media stats |
| charset-normalizer | `3.5.1-1` | No, offered in the panel | Transitive ReportLab dependency |

All required runtime system packages in the table are preinstalled. The PDF
Python packages are checked automatically on startup. If one is missing, the
panel shows `Missing dependencies detected.` and an `Install dependencies`
button. The button opens a terminal and the Omarchy authorization dialog before
anything is installed.

The terminal first lists the missing packages and the exact command, for
example:

```text
Missing packages:
  - python-pypdf

Full command (Omarchy will ask for your password before running it):
  /usr/bin/pkexec /usr/bin/pacman -S --needed --noconfirm python-pypdf

The full pacman output will be shown below.
```

The command uses a fixed allowlist of `python`, `python-charset-normalizer`,
`python-pillow`, `python-pypdf` and `python-reportlab`; it never executes
arbitrary user input. `pkexec` lets Omarchy show its native password prompt with
the exact command. After authorization, pacman's full output stays visible in
the terminal, followed by the exit status and a new dependency check. While
packages are missing, the startup check repeats every 10 seconds so the warning
disappears after a successful installation.

The same packages can be installed manually:

```sh
sudo pacman -S --needed python-reportlab python-pypdf python-pillow python-charset-normalizer
```

The check uses Python's module finder, so pip-installed packages are recognized
as well. Pillow must include JPEG, PNG, WebP, GIF, BMP and TIFF codecs; Arch's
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

Click the ePortfolio icon to open the panel. The panel has three tabs:
`New / Add`, `Overview` and `Export`. The list
icon opens all entries together, the tags button edits tags, the settings
button opens the settings file and the folder button opens the entries folder
in the default file manager. Buttons that open an editor or file chooser close
the panel first, then hand over to the external window.

### New / Add

The date fields default to today. With no field focused, Tab selects `Day`
(Shift+Tab selects `Year`). `Create & open` creates
`~/.local/state/eportfolio/entries/YYYY-MM-DD.md` if it does not exist and
opens it with the configured editor (`omawrite` by default). Pressing Enter in
any date field does the same;
Shift+Enter runs `Add media` for that date. New files start with a date
heading, the configured tag checklists and the entry body:

```markdown
# 07.12.2026
## Topics
- [x] School
- [ ] Projects

## Additional Details
- [ ] Reflection
- [ ] Research

Today I worked on ...
```

New entries end with two blank lines after the tag sections so writing can
start immediately. Mark a tag with `[x]` to assign it to the entry. The tag
sections are metadata and are not rendered in the PDF.

Existing entries keep their body; opening them refreshes the date heading and
tag sections. Checked tags are preserved and newly configured tags are added
unchecked in configuration order. When a configured tag is renamed, its
checkboxes in all entries are renamed too and keep their checked state. The date
heading is kept in sync with the entry file name. Older entries using `## Tags`
with `### Primary` / `### Secondary` or the previous `## Primary Tags` /
`## Secondary Tags` headings are converted when opened.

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

### Overview

The `Overview` tab shows `Words`, `Pages`, `Lines` and `Media` for all valid
dated entries and the final review:

- `Words` counts the text words in entry bodies, excluding Markdown formatting
  and the tag sections.
- `Lines` counts non-empty rendered lines after wrapping with the selected entry
  font and font size.
- `Pages` matches the PDF export plan: cover, contents, topic title pages, entry
  text pages, media pages and the final review.
- `Media` counts supported image and PDF attachment files in valid media date
  folders.

Below the stats, every dated entry is listed with its attachment count and its
attachments. Dates that only have attachments are listed too. Clicking an entry
closes the panel and opens its Markdown file with the configured editor; dates
without an entry file are not clickable. Each entry and each attachment has an X
button. Clicking it opens a confirmation dialog; `OK` confirms the deletion and
`Cancel` keeps the item.

Deleting an entry removes its `entries/YYYY-MM-DD.md` file, its section in
`entries/all-entries.md` and its sync state entry, while its attachments stay
and remain listed under that date. Deleting an attachment removes only that
file; the date folder is removed if it becomes empty.

Stats and the list refresh when the panel opens and after media, settings,
dependency, deletion or combined-entry sync changes. If the PDF layout
dependencies are unavailable, `Pages` shows `—` while the other counts remain
available.

### Edit all entries

The list button to the left of the tags and settings buttons combines every
dated entry into:

```text
~/.local/state/eportfolio/entries/all-entries.md
```

Opening it first synchronizes the latest individual files into the combined
file and then opens it with the configured editor. Entries are separated by
`---`:

```markdown
# ePortfolio - All entries
---

# 07.12.2026
## Topics
- [x] School
- [ ] Projects

## Additional Details
- [ ] Reflection

Today I worked on ...

---
# 08.12.2026
## Topics
- [ ] School
- [ ] Projects

## Additional Details
- [ ] Reflection

...
```

Opening the combined file also refreshes every tag section from `tags.json`.
Checked tags are preserved, newly configured tags are added unchecked in
configuration order, and unchecked tags that are no longer configured are
removed.

Edit the content of an entry, or add a new section with a `# DD.MM.YYYY` date
heading to create an entry. The plugin adds the `---` separators between entries
automatically. While the file is open, autosaved changes are copied back to the
matching `entries/YYYY-MM-DD.md` file shortly after saving. Changes made to
individual entries are merged back into the combined file the next time it is
opened. Older combined files using marker comments, `***`, `-------` separators
or the previous tag headings are converted automatically.

Removing a dated section does not delete its standalone entry. The entry is
preserved and restored into the combined file the next time it is opened. This
also protects entries when the combined file is only partially saved or a date
heading is temporarily malformed. Entry files are never deleted automatically.
To remove an entry permanently, use its X button in the `Overview` tab and
confirm with `OK`; this removes the dated file, its combined section and its
sync state, while attached media stays untouched. You can also delete both the
dated file and its section manually while the combined file is closed. If the
combined file is missing or empty, individual entries are kept and the combined
file is regenerated. If the same entry changed in both places before a sync, the
more recently modified file wins. Text before the first entry heading is treated
as a file header and preserved. The sync state is stored in
`~/.local/state/eportfolio/all-entries-sync.json`.

### Export

The `Export` tab edits the cover fields and output settings:

- name, school, year, class, subject
- entry font: `IBM Plex Mono` (default), `Outfit` or `Barlow Condensed`
- font size, `90%`, `100%` (default) or `110%`
- export folder, default `~/Documents/`
- file name, default `ePortfolio-{date}.pdf`

The default editor is configured only in
`~/.local/state/eportfolio/settings.json`; the gear button at the top right of
the panel opens that file. Changes are picked up automatically.

Cover fields are optional. Empty fields are omitted from the rendered cover.
The student name is title-cased and the subject is aligned with the
`ePortfolio` title. Entry and final-review text is justified with equal left and
right margins. Inline Markdown `*italic*` / `_italic_` and `**bold**` /
`__bold__` (and `***bold italic***`) is rendered; lines starting with `- `,
`* ` or `+ ` become bullet lists with hanging indents. `{date}` is replaced
with the export day as `YYYY-MM-DD`; `.pdf` is appended if the name has no PDF
suffix.

`Write Final Review` creates `entries/final-review.md` if needed and opens it
with the configured editor. Its content is appended after all dated entries
when exporting.

The exporter reads every valid `entries/YYYY-MM-DD.md` file and every valid
media date folder. Dates are sorted ascending. Text pages come first for each
date, followed by that date's media pages. A date with media but no Markdown
entry is still exported.

When the checked topic of a dated entry differs from the last topic shown, the
exporter inserts a topic title page before the first date of the new block. It
shows a small `Topic` label and the configured topic name in large type. Untagged
dates do not create a title page and do not reset the previous topic; a topic
that appears again after another topic starts a new block. Topic pages are
included in the page numbers shown in the contents and in the `Overview` page
count.

After the cover, a `Contents` page lists every exported date with its page
number and a clickable internal link. Entries are grouped under a `Topics:`
heading by configured topics first, then under an `Additional Details:` heading
by configured additional details. Both group headings are larger than the tag
labels and smaller than the `Contents` title. An entry with multiple checked tags
appears under each group. Entries without a configured tag are listed under
`Other entries`, and the final review is listed last. Every PDF page, including
the cover, contents and topic title pages, has a page number at the bottom.

The Export tab's `PDF language` selection switches generated labels between
English (the default) and German (`Deutsch`): `Contents` /
`Inhaltsverzeichnis`, `Topics:` / `Themen:`, `Additional Details:` /
`Zusätzliche Details:`, `Other entries` / `Weitere Einträge`, `Entries` /
`Einträge`, `Topic` / `Thema`, `Media` / `Medien`, `Final Review` /
`Abschlussreflexion`, and `Lesson` / `Stunde`; group continuations use
`(continued)` / `(Fortsetzung)`. Entry text, dates and configured tag names are
not translated.

Text pages show `DD.MM.YYYY` in the selected entry font at regular weight and a
larger size than the body. Continuation pages append `(current/total)` directly
to the date, for example `18.08.2026 (1/2)`. Entries with a topic show
`Lesson 3/4 of the topic <topic>` in English or `Stunde 3/4 des Themas <topic>`
in German on a second line beneath the date, where `3` is the chronological
position among entries sharing the entry's first configured topic and `4` is
the total for that topic; untagged entries omit this line. If an entry checks
multiple topics, the first one in `tags.json` is used. A thin
accent-colored rule below the header separates it from the body; it starts at
the date's left edge and spans 40% of the page width. When a sentence would
otherwise be split across pages, the whole sentence starts on the next page
unless it is longer than a full page. The entry area is shifted down to leave
space below the heading, while its bottom edge stays fixed. Media pages show
`Media DD.MM.YYYY (current/total)` with the counter omitted for a single page. A
selected PDF contributes one output page per source page, placed on a white
backdrop so its page background does not become transparent over the template.

The bundled `ePortfolioTemplate.pdf` supplies the cover and the background for
text and media pages. Fonts are bundled in `fonts/` (Barlow Condensed, IBM Plex
Mono and Outfit, with OFL licenses), so export works offline. Entry text uses
IBM Plex Mono by default; select Outfit or Barlow Condensed in the Export tab
or set `entryFont` in the settings JSON. IBM Plex Mono is rendered at 85% of the
selected font size so its monospaced lines stay narrower than Outfit. The
exporter still accepts matching fonts from a ZIP or system font directories,
and falls back to Helvetica. While an export runs, the Export button shows an
animated progress indicator.

## Dependencies

All required packages, exact tested versions and installation commands are
listed under [Requirements](#requirements). Missing PDF dependencies are
detected on startup and can be installed from the panel with a transparent
terminal workflow and Omarchy's `pkexec` password dialog.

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
  "entryFont": "IBM Plex Mono",
  "entryFontSize": 100,
  "language": "en",
  "editor": "omawrite",
  "destination": "~/Documents/",
  "filename": "ePortfolio-{date}.pdf"
}
```

`entryFont` accepts `IBM Plex Mono`, `Outfit` or `Barlow Condensed`; any other
value falls back to `IBM Plex Mono`. `entryFontSize` accepts `90`, `100` or
`110` (percent); any other value falls back to `100`. `language` accepts `en`
or `de`; any other value falls back to `en`. `editor` defaults to
`omawrite`; enter an app or executable command, optionally with space-separated
arguments, such as `typora`, `nvim` or `code --wait`. Empty or invalid values
fall back to `omawrite`. Neovim and other known terminal editors (`nvim`,
`neovim`, `vim`, `vi`, `nano`, `micro`, `helix`, `hx`) open through
`omarchy-launch-tui`; other commands are executed directly with the file path
appended. Paths containing spaces are not supported in the editor setting. It
is used for opening entries, the combined entries file and the final review.
`conf/settings.json` in
the plugin directory is only the initial default copied to the state directory
on first use. `destination` is expanded with `~`; if it is missing or not
writable, export falls back to `~/Documents/`.

Tags are stored in:

```text
~/.local/state/eportfolio/tags.json
```

The tag button next to the settings icon closes the panel and opens this file in
the system editor. The initial file has two empty strings:

```json
{
  "schemaVersion": 2,
  "topics": "",
  "additionalDetails": ""
}
```

`topics` drives the topic title pages and the chronological topic blocks;
`additionalDetails` is for content details. Enter tags in the strings separated
by commas or newlines:

```json
{
  "schemaVersion": 2,
  "topics": "School, Projects",
  "additionalDetails": "Reflection, Research"
}
```

Leave a string empty if that group should have no tags. Arrays such as
`["School", "Projects"]` are still accepted. After saving the file, reopen an
entry or the combined entries file to refresh the tag sections. When a tag is
renamed (its label changes in the same list), all entries are updated to the new
label and keep their checked state; the old label is removed instead of staying
checked. Unchecked tags that are no longer configured are dropped, and newly
configured tags are added unchecked in configuration order. Checked tags that
are removed without a rename stay checked.

Mark a tag in an entry by changing its checkbox from `- [ ]` to `- [x]`. The
table of contents groups entries under `Topics:` first, then under
`Additional Details:`; an entry with multiple checked tags appears under each
matching group.

`conf/tags.json` is only the initial default. Unchanged default files from older
plugin versions and older `primary` / `secondary` keys are migrated
automatically. Older entry headings are still read and converted to `## Topics`
and `## Additional Details` when an entry is opened. The plugin keeps the last
synchronized tag labels in `tags-state.json` next to `tags.json` to detect
renames; do not edit that file.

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
├── tags-state.json
├── entries/
│   ├── YYYY-MM-DD.md
│   └── final-review.md
└── media/
    └── YYYY-MM-DD/
        ├── image.png
        └── document.pdf
```

The state tree and migration archives are owner-only: directories use `0700`
and files use `0600`. Existing state is tightened on startup. Entry preparation,
combined-entry sync, PDF export and media import recreate missing state, entries
or media folders automatically. Symlinked state, entries, media, settings, tags
or final-review paths and symlinked entry/media write targets are rejected. PDF
export writes to a unique private staging file in the destination directory and
atomically replaces the target.

Entries without a configured tag are listed under `Other entries` whenever at
least one topic or additional-details group has matching dates. This includes
entries with no checked tags, entries whose only checked tags were removed from
the configuration, and media-only dates without a Markdown entry. If no
configured group has matching dates, the same list is labeled `Entries`.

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
- Bundled Outfit and Barlow Condensed have no italic files; when either is
  selected, italic text and date headers use synthetic oblique skew. IBM Plex
  Mono uses its bundled Italic and Bold Italic fonts.
- The final review file name is fixed as `entries/final-review.md`.
- PDF media pages are merged as vector pages. Images are embedded through
  ReportLab/Pillow. Unsupported media formats are rejected before copying.

## License

MIT. See `LICENSE`.
