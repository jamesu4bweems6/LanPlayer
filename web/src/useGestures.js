import { onBeforeUnmount, ref } from 'vue'

export function useGestures({ player, speed, position, duration, dragging, seek, toggle, tap, wake, loaded }) {
  const hint = ref('')
  let start, hold, single, hintTimer, lastZone, lastTap = 0

  function flash(text) {
    hint.value = text
    clearTimeout(hintTimer)
    hintTimer = setTimeout(() => { hint.value = '' }, 850)
  }
  function begin(e) {
    if (!e.isPrimary || !loaded.value || e.button !== 0) return
    player.value.setPointerCapture(e.pointerId)
    start = { x: e.clientX, y: e.clientY, at: position.value, width: player.value.clientWidth, id: e.pointerId }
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
    const dx = e.clientX - start.x, dy = e.clientY - start.y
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
