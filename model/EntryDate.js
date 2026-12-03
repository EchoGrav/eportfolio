function pad2(value) {
  var number = Number(value)
  return (number < 10 ? "0" : "") + String(number)
}

function daysInMonth(year, month) {
  var date = new Date(year, month, 0)
  return date.getDate()
}

function parseParts(dayText, monthText, yearText) {
  var dayTextValue = String(dayText === undefined || dayText === null ? "" : dayText).trim()
  var monthTextValue = String(monthText === undefined || monthText === null ? "" : monthText).trim()
  var yearTextValue = String(yearText === undefined || yearText === null ? "" : yearText).trim()

  if (!/^\d{1,2}$/.test(dayTextValue)) return null
  if (!/^\d{1,2}$/.test(monthTextValue)) return null
  if (!/^\d{4}$/.test(yearTextValue)) return null

  var day = Number(dayTextValue)
  var month = Number(monthTextValue)
  var year = Number(yearTextValue)

  if (year < 1900 || year > 2999) return null
  if (month < 1 || month > 12) return null
  if (day < 1 || day > daysInMonth(year, month)) return null

  return {
    day: pad2(day),
    month: pad2(month),
    year: String(year),
    key: String(year) + "-" + pad2(month) + "-" + pad2(day)
  }
}

function parseKey(keyText) {
  var value = String(keyText === undefined || keyText === null ? "" : keyText).trim()
  var match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value)
  if (!match) return null
  return parseParts(match[3], match[2], match[1])
}

function isValidKey(keyText) {
  return parseKey(keyText) !== null
}

function dateKey(dayText, monthText, yearText) {
  var parsed = parseParts(dayText, monthText, yearText)
  return parsed ? parsed.key : ""
}

function formatKey(keyText) {
  var parsed = parseKey(keyText)
  return parsed ? parsed.day + "." + parsed.month + "." + parsed.year : ""
}

function todayParts(now) {
  var date = now && typeof now.getFullYear === "function" ? now : new Date()
  return {
    day: pad2(date.getDate()),
    month: pad2(date.getMonth() + 1),
    year: String(date.getFullYear())
  }
}

function todayKey(now) {
  var parts = todayParts(now)
  return parts.year + "-" + parts.month + "-" + parts.day
}
