# ePortfolio / Lernjournal

A generic ePortfolio and learning journal plugin for [Omarchy](https://omarchy.org). Document learning situations across any school subject, keep entries organized per date and subject, and export them as a clean PDF report.

## Features

- **Bar widget** with live badge showing pending entries
- **Dashboard** with profile, statistics, and today's lessons
- **Journal editor** with quick mode (5 fields) and full mode (25+ fields)
- **History view** with date-based navigation and past entry review
- **Schedule manager** for recurring weekly, biweekly, and cycle-based lessons
- **Calendar view** with monthly navigation and day selection
- **Reminders** with configurable offset, interval, and max count
- **PDF export** via headless Chromium (cover page, structured entries)
- **German/English** bilingual UI (follows system locale)
- **Subject-neutral** — works for NaWi, Math, History, or any subject
- **Local-only** — no cloud, no telemetry, no network requests

## Installation

Copy or clone this plugin into your Omarchy plugins directory:

```bash
cp -r omarchy-eportfolio ~/.config/omarchy/plugins/io.github.echograv.eportfolio
```

Then reload Omarchy plugins (e.g. from the command palette or by restarting the shell).

## Configuration

### Profile

Set your name, school, and class in **Settings > Profile**. This data appears on the PDF cover page.

### Schedule

Add recurring lessons in **Schedule** view. Each entry has:

| Field | Description |
|-------|-------------|
| Day | Monday–Sunday |
| Time | Start time (HH:MM) |
| Subject | Any subject name |
| Duration | Lesson length in minutes (default: 45) |
| Pattern | Weekly, biweekly, or cycle-based recurrence |

#### Pattern Types

- **Weekly**: Every week on the same day
- **Biweekly**: Every 2 weeks (alternating)
- **Cycle**: Custom multi-week cycle (e.g., 3-week rotation)

The schedule determines which lessons appear on the dashboard each day.

### Reminders

Configure in **Settings > Reminders**:

| Setting | Default | Description |
|---------|---------|-------------|
| Enable | off | Turn reminders on |
| Offset | 10 min | Minutes after lesson ends before first reminder |
| Interval | 15 min | Minutes between repeated reminders |
| Max count | 5 | Maximum reminders per lesson |

Reminders use Omarchy's notification system and stop when an entry is completed.

### Subjects

Subjects are free-form strings — no predefined list. Type any subject name when creating schedule entries or journal entries.

## Journal Entry Fields

### Quick Mode

- Theme
- What was done?
- Summary
- What did I learn?
- Personal reflection

### Full Mode (adds)

- Results: individual work, group work, class test
- Learning progress: what was new, skills applied/improved, open questions
- Work behavior: participation, concentration, time management, what went well/difficult
- Social behavior: collaboration, what worked/didn't, lessons learned
- Personal reflection

## History

Browse past entries by date. Click any date to see its lessons and open individual entries for editing. Entries marked as "completed" are final; "draft" entries remain editable.

## PDF Export

Export generates a professional PDF with:

- **Cover page** with name, class, school, year
- **All journal entries** grouped by date
- Structured sections for each entry field

Requires `chromium` in PATH for headless PDF generation. If chromium is not available, an error message is shown.

Export is triggered from **Settings > Export**.

## Data Storage

All data is stored locally:

```
~/.local/state/eportfolio/
├── profile.json          # Student profile
├── subjects.json         # Subject list
├── schedule.json         # Weekly lesson schedule
├── config.json           # Reminder settings
├── days/
│   └── YYYY-MM-DD.json   # Daily lesson entries
└── journal/
    └── YYYY-MM-DD.json   # Journal content per day
```

## Dependencies

- **Omarchy** shell with Quickshell
- **chromium** (for PDF export only)

## Deinstallation

```bash
rm -rf ~/.config/omarchy/plugins/io.github.echograv.eportfolio
```

Data in `~/.local/state/eportfolio/` is preserved after deinstallation.

## Known Limitations

- PDF export requires chromium installed and available in PATH
- No calendar picker — history navigation is a simple date list
- Schedule editing is delete-only from the settings UI (add via config files)
- No drag-and-drop reordering of schedule entries

## License

MIT
