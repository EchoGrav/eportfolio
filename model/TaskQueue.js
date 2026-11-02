// Minimal FIFO queue used to serialize asynchronous file writes. The queue
// deliberately stores plain objects so the same implementation can be used
// from QML and from the dependency-free Node tests.

function create() {
  return { items: [], busy: false }
}

function enqueue(state, item) {
  state.items.push(item)
  return state.items.length
}

function begin(state) {
  if (!state || state.busy || state.items.length === 0) return null
  state.busy = true
  return state.items.shift()
}

function finish(state) {
  if (state) state.busy = false
}

function isBusy(state) {
  return !!(state && state.busy)
}

function size(state) {
  return state && state.items ? state.items.length : 0
}

function hasKey(state, key) {
  if (!state || !state.items) return false
  var wanted = String(key)
  for (var i = 0; i < state.items.length; i++) {
    if (String(state.items[i].key) === wanted) return true
  }
  return false
}
