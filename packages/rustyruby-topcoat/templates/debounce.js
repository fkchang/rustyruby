(() => {
  const timers = new WeakMap()
  document.addEventListener("input", event => {
    const field = event.target
    if (!field.matches("input[data-debounce]")) return
    clearTimeout(timers.get(field))
    if (event.isComposing) return
    timers.set(field, setTimeout(() => {
      if (field.isConnected) field.dispatchEvent(new Event("settled"))
    }, Number(field.dataset.debounce)))
  })
})()
