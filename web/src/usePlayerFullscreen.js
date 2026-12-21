import { onBeforeUnmount, onMounted, ref } from 'vue'

// Keep the wrapper (including our controls and captions) in fullscreen whenever possible.
// A native video presentation has its own controls and needs a visible text track.
export function usePlayerFullscreen({ screen, player, setNative, wake, flash }) {
  const fullscreen = ref(false)
  const fill = ref(false)
  const orientation = window.screen.orientation
  const canLock = ref(typeof orientation?.lock === 'function' && typeof orientation.unlock === 'function')
  const locked = ref(false)
  const locking = ref(false)
  let automatic = true
  let target = ''
  let requestId = 0
  let native = false
  let disposed = false
  let pending = false
  const element = () => document.fullscreenElement || document.webkitFullscreenElement

  function release() {
    try { orientation.unlock() } catch { /* The browser may already have released the lock. */ }
  }
  function unlock() {
    requestId++
    target = ''
    if (locked.value || locking.value) release()
    locked.value = locking.value = false
  }
  function currentDirection() {
    return matchMedia('(orientation: landscape)').matches ? 'landscape' : 'portrait'
  }
  async function lock(direction) {
    if (disposed || native || !fullscreen.value || !canLock.value || target === direction) return
    const id = ++requestId
    target = direction
    locking.value = true
    try {
      await orientation.lock(direction)
      // Fullscreen may have ended, or the next video may need the opposite direction.
      if (id !== requestId) {
        if (!target) release()
        return
      }
      locked.value = true
      if (!automatic) flash(direction === 'landscape' ? '已锁定横屏' : '已锁定竖屏')
    } catch (error) {
      if (id !== requestId) return
      if (locked.value) release()
      locked.value = false
      target = ''
      if (!automatic) flash('浏览器无法锁定屏幕方向')
      if (error?.name === 'NotSupportedError') canLock.value = false
      automatic = false
    } finally {
      if (id === requestId) locking.value = false
    }
  }
  function orient() {
    const video = player.value
    if (!automatic || !video?.videoWidth || !video.videoHeight) return
    const { videoWidth: w, videoHeight: h } = video
    lock(w === h ? currentDirection() : w > h ? 'landscape' : 'portrait')
  }
  function toggleOrientation() {
    automatic = false
    if (locked.value) {
      unlock()
      flash('已解除方向锁定')
    } else lock(currentDirection())
    wake()
  }

  function changed() {
    if (disposed) return
    fullscreen.value = native || element() === screen.value
    if (!fullscreen.value) fill.value = false
    if (!fullscreen.value || native) {
      automatic = true
      unlock()
    } else orient()
    wake()
  }
  function nativeChanged(active) {
    if (disposed || native === active) return
    native = active
    setNative(active)
    changed()
  }
  function beginNative() { nativeChanged(true) }
  function endNative() { nativeChanged(false) }
  async function exit() {
    const el = player.value
    if (native || el?.webkitDisplayingFullscreen) {
      el?.webkitExitFullscreen?.()
    } else if (element() === screen.value) {
      const leave = document.exitFullscreen || document.webkitExitFullscreen
      await leave?.call(document)
    }
    changed()
  }
  async function full() {
    if (pending || disposed) return
    pending = true
    try {
      const el = player.value
      if (fullscreen.value) {
        await exit()
        return
      }
      const root = screen.value
      const request = root.requestFullscreen || root.webkitRequestFullscreen
      if (request && (root.requestFullscreen ? document.fullscreenEnabled !== false : document.webkitFullscreenEnabled !== false)) {
        try {
          if (root.requestFullscreen) await request.call(root, { navigationUI: 'hide' })
          else await request.call(root)
          if (disposed && element() === root) {
            const leave = document.exitFullscreen || document.webkitExitFullscreen
            await leave?.call(document)
          } else changed()
          return
        } catch (error) {
          if (!el.webkitEnterFullscreen) throw error
        }
      }
      if (el.webkitEnterFullscreen && el.webkitSupportsFullscreen !== false) el.webkitEnterFullscreen()
      else throw new Error('Fullscreen unavailable')
    } catch {
      if (!disposed) flash('无法切换全屏，请尝试横屏观看')
    } finally {
      pending = false
      if (!disposed) wake()
    }
  }
  function toggleFit() {
    fill.value = !fill.value
    flash(fill.value ? '已铺满屏幕，边缘可能被裁切' : '已显示完整画面')
    wake()
  }

  onMounted(() => {
    document.addEventListener('fullscreenchange', changed)
    document.addEventListener('webkitfullscreenchange', changed)
    player.value.addEventListener('webkitbeginfullscreen', beginNative)
    player.value.addEventListener('webkitendfullscreen', endNative)
    player.value.addEventListener('loadedmetadata', orient)
    player.value.addEventListener('resize', orient)
    window.addEventListener('pagehide', unlock)
    window.addEventListener('pageshow', changed)
  })
  onBeforeUnmount(() => {
    disposed = true
    document.removeEventListener('fullscreenchange', changed)
    document.removeEventListener('webkitfullscreenchange', changed)
    player.value.removeEventListener('webkitbeginfullscreen', beginNative)
    player.value.removeEventListener('webkitendfullscreen', endNative)
    player.value.removeEventListener('loadedmetadata', orient)
    player.value.removeEventListener('resize', orient)
    window.removeEventListener('pagehide', unlock)
    window.removeEventListener('pageshow', changed)
    unlock()
    if (fullscreen.value) exit().catch(() => {})
  })
  return { fullscreen, fill, full, toggleFit, canLock, locked, locking, toggleOrientation }
}
