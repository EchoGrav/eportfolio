// i18n/I18n.js — Lightweight translation helper.
// Convention: t(lang, key) returns the translated string.
// Languages: "de" (German), "en" (English fallback).
// Resolve language from system locale or settings override.

var _de = {
  "bar.tooltip": "ePortfolio",
  "bar.badge.pending": "%1 offen",

  "panel.title": "Lernjournal",
  "panel.subtitle": "Erfasse deine Lernsituationen",
  "panel.demoNotice": "Dies ist eine Demo-Ansicht. Die Daten werden nicht gespeichert.",
  "panel.loadingNotice": "Daten werden geladen …",
  "panel.errorNotice": "Fehler beim Zugriff auf die Daten.",

  "nav.dashboard": "Übersicht",
  "nav.history": "Historie",
  "nav.settings": "Einstellungen",
  "nav.schedule": "Stundenplan",

  "profile.section": "Schülerprofil",
  "profile.student": "Schüler",
  "profile.school": "Schule",
  "profile.class": "Klasse",
  "profile.year": "Schuljahr",
  "profile.notSet": "—",

  "stats.section": "Statistik",
  "stats.label.entries": "Einträge",
  "stats.label.thisWeek": "Diese Woche",
  "stats.label.subjects": "Fächer",

  "today.section": "Heute",
  "today.noLessons": "Keine Unterrichtsstunden geplant",
  "today.pending": "offen",
  "today.completed": "erledigt",
  "today.allDone": "Alles erledigt!",

  "schedule.section": "Stundenplan",
  "schedule.addEntry": "Stunde hinzufügen",
  "schedule.subject": "Fach",
  "schedule.day": "Wochentag",
  "schedule.time": "Uhrzeit",
  "schedule.duration": "Dauer (Min.)",
  "schedule.enabled": "Aktiviert",
  "schedule.monday": "Montag",
  "schedule.tuesday": "Dienstag",
  "schedule.wednesday": "Mittwoch",
  "schedule.thursday": "Donnerstag",
  "schedule.friday": "Freitag",
  "schedule.saturday": "Samstag",
  "schedule.sunday": "Sonntag",

  "entry.section": "Journal-Eintrag",
  "entry.new": "Neuer Eintrag",
  "entry.edit": "Eintrag bearbeiten",
  "entry.quickMode": "Schnellmodus",
  "entry.fullMode": "Vollständiger Modus",
  "entry.save": "Speichern",
  "entry.discard": "Verwerfen",
  "entry.completed": "Abgeschlossen",
  "entry.draft": "Entwurf",

  "entry.theme": "Thema",
  "entry.theme.placeholder": "Was war das Thema?",
  "entry.summary": "Zusammenfassung",
  "entry.summary.placeholder": "Kurze Zusammenfassung der Stunde",
  "entry.whatWasDone": "Was wurde gemacht?",
  "entry.whatWasDone.placeholder": "Beschreibe, was du gemacht hast",

  "entry.results": "Ergebnisse",
  "entry.individualWork": "Einzelarbeit",
  "entry.groupWork": "Gruppenarbeit",
  "entry.classTest": "Klassenarbeit",

  "entry.learning": "Lernfortschritt",
  "entry.whatLearned": "Was habe ich gelernt?",
  "entry.whatLearned.placeholder": "Neue Erkenntnisse und Kenntnisse",
  "entry.whatWasNew": "Was war neu?",
  "entry.whatWasNew.placeholder": "Neue Inhalte oder Methoden",
  "entry.skillsApplied": "Fähigkeiten angewendet",
  "entry.skillsImproved": "Fähigkeiten verbessert",
  "entry.wantToUnderstand": "Noch genauer verstehen",
  "entry.openQuestions": "Offene Fragen",

  "entry.workBehavior": "Arbeitsverhalten",
  "entry.participation": "Mitarbeit",
  "entry.concentration": "Konzentration",
  "entry.timeManagement": "Zeitmanagement",
  "entry.whatWentWell": "Was ist gut gelungen?",
  "entry.whatWasDifficult": "Was war schwierig?",
  "entry.whatCanBeImproved": "Was kann verbessert werden?",

  "entry.social": "Sozialverhalten",
  "entry.collaboration": "Zusammenarbeit",
  "entry.socialWhatWorked": "Was hat gut funktioniert?",
  "entry.socialWhatDidnt": "Was hat nicht funktioniert?",
  "entry.socialCanBeImproved": "Was kann verbessert werden?",
  "entry.socialLearned": "Was habe ich gelernt?",

  "entry.reflection": "Persönliche Reflexion",
  "entry.reflection.placeholder": "Deine persönlichen Gedanken zur Stunde …",

  "entries.section": "Heutige Einträge",
  "entries.empty": "Noch keine Einträge",
  "entries.emptyHint": "Klicke auf \u201ENeuer Eintrag\u201C, um loszulegen.",

  "history.title": "Historie",
  "history.noEntries": "Keine Einträge vorhanden",
  "history.entriesFor": "Einträge für %1",

  "settings.title": "Einstellungen",
  "settings.profile": "Profil",
  "settings.schedule": "Stundenplan",
  "settings.reminders": "Erinnerungen",
  "settings.export": "Export",
  "settings.storage": "Speicher",

  "reminder.enabled": "Erinnerungen aktivieren",
  "reminder.offset": "Erster Reminder nach Unterrichtsende (Min.)",
  "reminder.interval": "Intervall (Min.)",
  "reminder.maxCount": "Maximale Anzahl",

  "export.button": "PDF exportieren",
  "export.singleDay": "Aktuellen Tag exportieren",
  "export.dateRange": "Zeitraum exportieren",
  "export.allEntries": "Gesamtes Portfolio exportieren",
  "export.bySubject": "Nach Fach exportieren",
  "export.nothing": "Keine Daten zum Exportieren vorhanden",
  "export.success": "PDF erfolgreich exportiert",
  "export.failed": "Export fehlgeschlagen",
  "export.dependencyMissing": "PDF-Tool nicht verfügbar",

  "hints.navigation": "Tab = nächstes Panel · Esc = schließen",
  "hints.save": "Strg+S = speichern",
  "hints.escCancel": "Esc = abbrechen",

  "days.monday": "Montag",
  "days.tuesday": "Dienstag",
  "days.wednesday": "Mittwoch",
  "days.thursday": "Donnerstag",
  "days.friday": "Freitag",
  "days.saturday": "Samstag",
  "days.sunday": "Sonntag",

  "common.save": "Speichern",
  "common.cancel": "Abbrechen",
  "common.delete": "Löschen",
  "common.edit": "Bearbeiten",
  "common.add": "Hinzufügen",
  "common.remove": "Entfernen",
  "common.close": "Schließen",
  "common.back": "Zurück",
  "common.next": "Weiter",
  "common.confirm": "Bestätigen",
  "common.yes": "Ja",
  "common.no": "Nein",
  "common.ok": "OK",
  "common.error": "Fehler",
  "common.success": "Erfolg",
  "common.loading": "Laden …",
  "common.none": "Keine",
  "common.all": "Alle",

  "calendar.months.0": "Januar",
  "calendar.months.1": "Februar",
  "calendar.months.2": "März",
  "calendar.months.3": "April",
  "calendar.months.4": "Mai",
  "calendar.months.5": "Juni",
  "calendar.months.6": "Juli",
  "calendar.months.7": "August",
  "calendar.months.8": "September",
  "calendar.months.9": "Oktober",
  "calendar.months.10": "November",
  "calendar.months.11": "Dezember",
  "calendar.weekdays.short.0": "Mo",
  "calendar.weekdays.short.1": "Di",
  "calendar.weekdays.short.2": "Mi",
  "calendar.weekdays.short.3": "Do",
  "calendar.weekdays.short.4": "Fr",
  "calendar.weekdays.short.5": "Sa",
  "calendar.weekdays.short.6": "So",
  "calendar.today": "Heute",
  "calendar.selected": "Ausgewählt",
  "calendar.lessons": "%1 Stunden",

  "pattern.weekly": "Wöchentlich",
  "pattern.biweekly": "14-tägig",
  "pattern.cycle": "Zyklisch (%1 Wochen)",
  "pattern.startDate": "Beginn",
  "pattern.endDate": "Ende",
  "pattern.cycleWeeks": "Zykluslänge",
  "pattern.add": "Muster hinzufügen",
  "pattern.edit": "Muster bearbeiten",

  "schedule.addForDate": "Stunde für %1 hinzufügen",
  "schedule.entriesForDate": "Stunden am %1",
  "schedule.noEntriesForDate": "Keine Stunden an diesem Tag",
  "schedule.patternType": "Muster-Typ"
};

var _en = {
  "bar.tooltip": "ePortfolio",
  "bar.badge.pending": "%1 pending",

  "panel.title": "Learning Journal",
  "panel.subtitle": "Record your learning situations",
  "panel.demoNotice": "This is a demo view. Your data is not saved.",
  "panel.loadingNotice": "Loading data …",
  "panel.errorNotice": "Error accessing data.",

  "nav.dashboard": "Dashboard",
  "nav.history": "History",
  "nav.settings": "Settings",
  "nav.schedule": "Schedule",

  "profile.section": "Student Profile",
  "profile.student": "Student",
  "profile.school": "School",
  "profile.class": "Class",
  "profile.year": "School Year",
  "profile.notSet": "—",

  "stats.section": "Statistics",
  "stats.label.entries": "Entries",
  "stats.label.thisWeek": "This Week",
  "stats.label.subjects": "Subjects",

  "today.section": "Today",
  "today.noLessons": "No lessons scheduled",
  "today.pending": "pending",
  "today.completed": "completed",
  "today.allDone": "All done!",

  "schedule.section": "Schedule",
  "schedule.addEntry": "Add Lesson",
  "schedule.subject": "Subject",
  "schedule.day": "Day",
  "schedule.time": "Time",
  "schedule.duration": "Duration (min.)",
  "schedule.enabled": "Enabled",
  "schedule.monday": "Monday",
  "schedule.tuesday": "Tuesday",
  "schedule.wednesday": "Wednesday",
  "schedule.thursday": "Thursday",
  "schedule.friday": "Friday",
  "schedule.saturday": "Saturday",
  "schedule.sunday": "Sunday",

  "entry.section": "Journal Entry",
  "entry.new": "New Entry",
  "entry.edit": "Edit Entry",
  "entry.quickMode": "Quick Mode",
  "entry.fullMode": "Full Mode",
  "entry.save": "Save",
  "entry.discard": "Discard",
  "entry.completed": "Completed",
  "entry.draft": "Draft",

  "entry.theme": "Theme",
  "entry.theme.placeholder": "What was the topic?",
  "entry.summary": "Summary",
  "entry.summary.placeholder": "Brief summary of the lesson",
  "entry.whatWasDone": "What was done?",
  "entry.whatWasDone.placeholder": "Describe what you did",

  "entry.results": "Results",
  "entry.individualWork": "Individual Work",
  "entry.groupWork": "Group Work",
  "entry.classTest": "Class Test",

  "entry.learning": "Learning Progress",
  "entry.whatLearned": "What did I learn?",
  "entry.whatLearned.placeholder": "New insights and knowledge",
  "entry.whatWasNew": "What was new?",
  "entry.whatWasNew.placeholder": "New content or methods",
  "entry.skillsApplied": "Skills applied",
  "entry.skillsImproved": "Skills improved",
  "entry.wantToUnderstand": "Want to understand better",
  "entry.openQuestions": "Open questions",

  "entry.workBehavior": "Work Behavior",
  "entry.participation": "Participation",
  "entry.concentration": "Concentration",
  "entry.timeManagement": "Time Management",
  "entry.whatWentWell": "What went well?",
  "entry.whatWasDifficult": "What was difficult?",
  "entry.whatCanBeImproved": "What can be improved?",

  "entry.social": "Social Behavior",
  "entry.collaboration": "Collaboration",
  "entry.socialWhatWorked": "What worked well?",
  "entry.socialWhatDidnt": "What didn't work?",
  "entry.socialCanBeImproved": "What can be improved?",
  "entry.socialLearned": "What did I learn?",

  "entry.reflection": "Personal Reflection",
  "entry.reflection.placeholder": "Your personal thoughts about the lesson …",

  "entries.section": "Today's Entries",
  "entries.empty": "No entries yet",
  "entries.emptyHint": "Click \"New Entry\" to get started.",

  "history.title": "History",
  "history.noEntries": "No entries available",
  "history.entriesFor": "Entries for %1",

  "settings.title": "Settings",
  "settings.profile": "Profile",
  "settings.schedule": "Schedule",
  "settings.reminders": "Reminders",
  "settings.export": "Export",
  "settings.storage": "Storage",

  "reminder.enabled": "Enable reminders",
  "reminder.offset": "First reminder after lesson ends (min.)",
  "reminder.interval": "Interval (min.)",
  "reminder.maxCount": "Maximum count",

  "export.button": "Export PDF",
  "export.singleDay": "Export current day",
  "export.dateRange": "Export date range",
  "export.allEntries": "Export entire portfolio",
  "export.bySubject": "Export by subject",
  "export.nothing": "No data to export",
  "export.success": "PDF exported successfully",
  "export.failed": "Export failed",
  "export.dependencyMissing": "PDF tool not available",

  "hints.navigation": "Tab = next panel · Esc = close",
  "hints.save": "Ctrl+S = save",
  "hints.escCancel": "Esc = cancel",

  "days.monday": "Monday",
  "days.tuesday": "Tuesday",
  "days.wednesday": "Wednesday",
  "days.thursday": "Thursday",
  "days.friday": "Friday",
  "days.saturday": "Saturday",
  "days.sunday": "Sunday",

  "common.save": "Save",
  "common.cancel": "Cancel",
  "common.delete": "Delete",
  "common.edit": "Edit",
  "common.add": "Add",
  "common.remove": "Remove",
  "common.close": "Close",
  "common.back": "Back",
  "common.next": "Next",
  "common.confirm": "Confirm",
  "common.yes": "Yes",
  "common.no": "No",
  "common.ok": "OK",
  "common.error": "Error",
  "common.success": "Success",
  "common.loading": "Loading …",
  "common.none": "None",
  "common.all": "All",

  "calendar.months.0": "January",
  "calendar.months.1": "February",
  "calendar.months.2": "March",
  "calendar.months.3": "April",
  "calendar.months.4": "May",
  "calendar.months.5": "June",
  "calendar.months.6": "July",
  "calendar.months.7": "August",
  "calendar.months.8": "September",
  "calendar.months.9": "October",
  "calendar.months.10": "November",
  "calendar.months.11": "December",
  "calendar.weekdays.short.0": "Mo",
  "calendar.weekdays.short.1": "Tu",
  "calendar.weekdays.short.2": "We",
  "calendar.weekdays.short.3": "Th",
  "calendar.weekdays.short.4": "Fr",
  "calendar.weekdays.short.5": "Sa",
  "calendar.weekdays.short.6": "Su",
  "calendar.today": "Today",
  "calendar.selected": "Selected",
  "calendar.lessons": "%1 lessons",

  "pattern.weekly": "Weekly",
  "pattern.biweekly": "Biweekly",
  "pattern.cycle": "Cycle (%1 weeks)",
  "pattern.startDate": "Start",
  "pattern.endDate": "End",
  "pattern.cycleWeeks": "Cycle length",
  "pattern.add": "Add pattern",
  "pattern.edit": "Edit pattern",

  "schedule.addForDate": "Add lesson for %1",
  "schedule.entriesForDate": "Lessons on %1",
  "schedule.noEntriesForDate": "No lessons on this day",
  "schedule.patternType": "Pattern type"
};

var _messages = { de: _de, en: _en };

function t(lang, key) {
  var msgs = _messages[lang] || _messages["en"];
  return msgs[key] || key;
}

function tf(lang, key, args) {
  var msg = t(lang, key)
  if (!args) return msg
  for (var i = 0; i < args.length; i++) {
    msg = msg.replace("%" + (i + 1), String(args[i]))
  }
  return msg
}

function resolveLanguage(systemLocale, settingsLanguage) {
  if (settingsLanguage && settingsLanguage.length >= 2)
    return settingsLanguage;

  var short = String(systemLocale || "").slice(0, 2).toLowerCase();
  if (short === "de" || short === "en") return short;
  return "de";
}

function localeName(lang) {
  if (lang === "de") return "de_DE";
  return "en_US";
}

function dayLabel(lang, dayKey) {
  return t(lang, "days." + dayKey)
}
