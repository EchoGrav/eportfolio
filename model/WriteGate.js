function create() {
  return { waiters: [] }
}

function wait(gate, pending, key, callback) {
  if (!pending) {
    callback()
    return false
  }
  gate.waiters.push({ key: String(key), callback: callback })
  return true
}

function notify(gate, hasPending) {
  var waiting = gate.waiters || []
  gate.waiters = []
  for (var i = 0; i < waiting.length; i++) {
    var pending = true
    try { pending = hasPending(waiting[i].key) } catch (error) { pending = true }
    if (pending) gate.waiters.push(waiting[i])
    else {
      try { waiting[i].callback() } catch (error) {}
    }
  }
}

function size(gate) {
  return gate && gate.waiters ? gate.waiters.length : 0
}
