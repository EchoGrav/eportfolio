function create() {
  return { failures: {}, errors: {} }
}

function markFailed(state, key, message) {
  var wanted = String(key)
  state.failures[wanted] = true
  state.errors[wanted] = String(message || "")
}

function markSaved(state, key) {
  var wanted = String(key)
  delete state.failures[wanted]
  delete state.errors[wanted]
}

function reset(state, key) {
  markSaved(state, key)
}

function hasFailure(state, key) {
  if (!state || !state.failures) return false
  var wanted = String(key)
  return Object.prototype.hasOwnProperty.call(state.failures, wanted)
    && !!state.failures[wanted]
}

function errorFor(state, key) {
  if (!state || !state.errors) return ""
  var wanted = String(key)
  return Object.prototype.hasOwnProperty.call(state.errors, wanted)
    ? String(state.errors[wanted] || "")
    : ""
}
