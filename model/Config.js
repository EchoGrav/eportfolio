// model/Config.js — ePortfolio configuration (schema v1).
// Pure functions: no imports, no side effects, no `.pragma library` so the file
// can be exercised by dependency-free Node tests.

var CURRENT_VERSION = 1;

var LANGUAGES = ["", "de", "en"];

// Keep these in sync with manifest.json -> barWidget.schema.
var BOUNDS = {
  reminderOffsetMinutes: { min: 1, max: 60, fallback: 10 },
  reminderIntervalMinutes: { min: 5, max: 120, fallback: 15 },
  reminderMaxCount: { min: 1, max: 20, fallback: 5 }
};

function defaults() {
  return {
    schemaVersion: CURRENT_VERSION,
    language: "",
    remindersEnabled: false,
    reminderOffsetMinutes: BOUNDS.reminderOffsetMinutes.fallback,
    reminderIntervalMinutes: BOUNDS.reminderIntervalMinutes.fallback,
    reminderMaxCount: BOUNDS.reminderMaxCount.fallback,
    exportDir: ""
  };
}

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function hasOwn(object, key) {
  return Object.prototype.hasOwnProperty.call(object, key);
}

function normalizeLanguage(value) {
  var s = String(value == null ? "" : value);
  return s === "de" || s === "en" ? s : "";
}

function normalizeBoolean(value, fallback) {
  return typeof value === "boolean" ? value : fallback;
}

function normalizeString(value, fallback) {
  return typeof value === "string" ? value.trim() : fallback;
}

// Missing/invalid values fall back. Numeric strings are accepted. Values outside
// the manifest bounds are clamped instead of discarded so a typo cannot disable
// an otherwise valid setting.
function boundedInteger(value, spec) {
  if (value === undefined || value === null || value === "") return spec.fallback;
  var n = Number(value);
  if (!isFinite(n)) return spec.fallback;
  n = Math.round(n);
  return Math.min(spec.max, Math.max(spec.min, n));
}

function normalize(raw) {
  var d = isPlainObject(raw) ? raw : {};
  return {
    schemaVersion: CURRENT_VERSION,
    language: normalizeLanguage(d.language),
    remindersEnabled: normalizeBoolean(d.remindersEnabled, false),
    reminderOffsetMinutes: boundedInteger(d.reminderOffsetMinutes, BOUNDS.reminderOffsetMinutes),
    reminderIntervalMinutes: boundedInteger(d.reminderIntervalMinutes, BOUNDS.reminderIntervalMinutes),
    reminderMaxCount: boundedInteger(d.reminderMaxCount, BOUNDS.reminderMaxCount),
    exportDir: normalizeString(d.exportDir, "")
  };
}

// Returns null for a file written by a newer schema. The Service must then leave
// that file untouched instead of writing normalized defaults over it.
function migrate(data) {
  if (!isPlainObject(data)) return defaults();
  var hasVersion = hasOwn(data, "schemaVersion")
    && data.schemaVersion !== undefined
    && data.schemaVersion !== null
    && data.schemaVersion !== "";
  if (!hasVersion) return normalize(data);

  var v = Number(data.schemaVersion);
  // Non-numeric, zero, or newer versions are not understood. The Service must
  // leave those files untouched rather than replacing them with defaults.
  if (!isFinite(v) || v < 1 || v > CURRENT_VERSION) return null;
  return normalize(data);
}

// Apply a partial update on top of a complete config. Re-normalizing the merged
// object guarantees that one setting can never drop language, exportDir, or any
// other key from the persisted file.
function merge(base, patch) {
  var next = normalize(base);
  if (isPlainObject(patch)) {
    if (hasOwn(patch, "language")) next.language = patch.language;
    if (hasOwn(patch, "remindersEnabled")) next.remindersEnabled = patch.remindersEnabled;
    if (hasOwn(patch, "reminderOffsetMinutes")) next.reminderOffsetMinutes = patch.reminderOffsetMinutes;
    if (hasOwn(patch, "reminderIntervalMinutes")) next.reminderIntervalMinutes = patch.reminderIntervalMinutes;
    if (hasOwn(patch, "reminderMaxCount")) next.reminderMaxCount = patch.reminderMaxCount;
    if (hasOwn(patch, "exportDir")) next.exportDir = patch.exportDir;
  }
  return normalize(next);
}

function normalizeAbsolutePath(value) {
  var parts = String(value).split("/")
  var out = []
  for (var i = 0; i < parts.length; i++) {
    var part = parts[i]
    if (part === "" || part === ".") continue
    if (part === "..") {
      if (out.length > 0) out.pop()
      continue
    }
    out.push(part)
  }
  return "/" + out.join("/")
}

// Empty exportDir means HOME/Documents. A leading "~/" is expanded so users can
// put that in the JSON config without needing a shell. Relative paths are not
// anchored to an unpredictable working directory; they fall back to Documents.
function resolveExportDir(value, home) {
  var s = normalizeString(value, "")
  var base = normalizeString(home, "")
  var fallback = normalizeAbsolutePath(base + "/Documents")
  if (s === "") return fallback
  if (s === "~") s = base
  else if (s.indexOf("~/") === 0) s = base + s.slice(1)
  if (s === "" || s.charAt(0) !== "/") return fallback
  var normalized = normalizeAbsolutePath(s)
  if (normalized === "/") return fallback
  return normalized
}
