.pragma library

// The words for the records of skein-core usage, shared by everything that shows them.

// The agents whose usage skein-core can read
var agents = ["claude", "codex", "opencode", "gemini"]

// "YYYY-MM-DD" as a local date: new Date(text) would take it as UTC
function localDate(text) {
  var parts = String(text).split("-")
  return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
}

function isToday(text) {
  return localDate(text).toDateString() === new Date().toDateString()
}

function dayLabel(text) {
  return isToday(text) ? "Today" : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][localDate(text).getDay()]
}

function limitLabel(windowMinutes) {
  if (windowMinutes === null || windowMinutes === undefined) {
    return "Limit"
  }
  return windowMinutes >= 7 * 24 * 60 ? "Weekly" : "Session"
}

// Why there are no limits, or nothing for an agent that has none to report
function limitsNote(record) {
  switch (record ? record.limits_unknown : null) {
  case "not_set_up":
    return "Run skein-agents-setup claude to show session and weekly limits."
  case "no_recent_data":
    return "Limits appear after your next " + (record.id === "claude" ? "Claude Code" : record.name) + " message."
  case "unreadable":
    return "Limits are unknown: the saved file could not be read."
  }
  return ""
}

// Why the tokens are not known, or nothing when they are
function usageNote(record) {
  if (!record || record.days !== null) {
    return ""
  }
  return record.usage_unknown === "sqlite3_missing"
    ? "Usage is unknown: the sqlite3 program is not installed."
    : "Usage is unknown: its files could not be read."
}

function modelName(name) {
  return name === null ? "Unknown" : name
}
