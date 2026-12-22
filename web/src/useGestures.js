import { onBeforeUnmount, ref } from 'vue'

export function useGestures({ player, speed, position, duration, dragging, seek, toggle, tap, wake, loaded, rotated }) {
  const hint = ref('')
  let start, hold, single, hintTimer, lastZone, lastTap = 0

  function flash(text) {
    hint.value = text
    clearTimeout(hintTimer)
    hintTimer = setTimeout(() => { hint.value = '' }, 850)
  }
  function coords(e, target) {
    const rect = target.getBoundingClientRect()
    if (rotated?.value) {
      return { x: e.clientY - rect.top, y: rect.right - e.clientX, width: rect.height || innerHeight }
    }
    return { x: e.clientX - rect.left, y: e.clientY - rect.top, width: rect.width || innerWidth }
  }
  function begin(e) {
    if (!e.isPrimary || !loaded.value || e.button !== 0) return
    const target = e.currentTarget || player.value
    target.setPointerCapture?.(e.pointerId)
    const pt = coords(e, target)
    start = { x: pt.x, y: pt.y, at: position.value, width: pt.width, id: e.pointerId, target }
    clearTimeout(hold)
    hold = setTimeout(() => {
      if (!start || player.value.paused) return
      start.held = true
      player.value.playbackRate = Math.max(speed.value, 2)
      clearTimeout(hintTimer)
      hint.value = '正在 ' + player.value.playbackRate + '× 快进'
    }, 440)
  }
  function move(e) {
    if (!start || start.id !== e.pointerId || start.held) return
    const pt = coords(e, start.target)
    const dx = pt.x - start.x, dy = pt.y - start.y
    if (!start.sliding && Math.max(Math.abs(dx), Math.abs(dy)) < 10) return
    clearTimeout(hold)
    if (!start.sliding && Math.abs(dy) > Math.abs(dx)) { start = null; return }
    start.sliding = true
    clearTimeout(single)
    dragging.value = Math.min(duration.value, Math.max(0, start.at + dx / start.width * Math.min(duration.value, 180)))
    wake()
  }
  function end(e) {
    if (!start || start.id !== e.pointerId) return
    clearTimeout(hold)
    const gesture = start
    start = null
    if (gesture.held) {
      player.value.playbackRate = speed.value
      hint.value = ''
      return
    }
    if (gesture.sliding) {
      seek(dragging.value)
      return
    }
    const zone = gesture.x / gesture.width < .34 ? -1 : gesture.x / gesture.width > .66 ? 1 : 0
    const now = performance.now()
    clearTimeout(single)
    if (lastZone === zone && now - lastTap < 290) {
      if (zone === 0) toggle()
      else {
        seek(position.value + zone * 10)
        flash(zone < 0 ? '后退 10 秒' : '前进 10 秒')
      }
      lastZone = null
    } else {
      lastTap = now
      lastZone = zone
      single = setTimeout(tap, 290)
    }
  }
  function reset() {
    if (start?.held && player.value) player.value.playbackRate = speed.value
    hint.value = ''
    start = null
    lastZone = null
    dragging.value = null
    clearTimeout(hold)
    clearTimeout(single)
    clearTimeout(hintTimer)
  }
  onBeforeUnmount(reset)
  return { begin, move, end, reset, flash, hint }
}
