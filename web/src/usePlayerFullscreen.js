import { onBeforeUnmount, onMounted, ref } from 'vue'

// Keep the wrapper (including our controls, aspect/fill scaling, and captions)
// in fullscreen whenever possible. On iPhone, where Element.requestFullscreen is
// unavailable, use a CSS web-fullscreen (auto-rotating landscape videos when
// held portrait) so custom cover/stretch/zoom modes work without black bars,
// while still exposing native webkitEnterFullscreen as an explicit option.
export function usePlayerFullscreen({ screen, player, setNative, wake, flash }) {
  const fullscreen = ref(false)
  const webFullscreen = ref(false)
  const rotated = ref(false)
  const canRotate = ref(false)
  const canNative = ref(false)
  const orientation = window.screen.orientation
  const canLock = ref(typeof orientation?.lock === 'function' && typeof orientation.unlock === 'function')
  const locked = ref(false)
  const locking = ref(false)
  let automatic = true
  let manualRotate = null
  let target = ''
  let requestId = 0
  let native = false
  let disposed = false
  let pending = false
  const element = () => document.fullscreenElement || document.webkitFullscreenElement

  function supportsElementFullscreen() {
    const root = screen.value
    if (!root) return false
    if (typeof root.requestFullscreen === 'function' && document.fullscreenEnabled !== false) return true
    if (typeof root.webkitRequestFullscreen === 'function' && document.webkitFullscreenEnabled !== false) return true
    return false
  }
  function refreshCapabilities() {
    const el = player.value
    canNative.value = !supportsElementFullscreen() &&
      typeof el?.webkitEnterFullscreen === 'function' &&
      el.webkitSupportsFullscreen !== false
  }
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
    if (disposed || native || webFullscreen.value || !fullscreen.value || !canLock.value || target === direction) return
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
  function updateWebRotation() {
    if (!webFullscreen.value || native) {
      rotated.value = false
      canRotate.value = false
      return
    }
    const portraitViewport = window.innerHeight > window.innerWidth
    canRotate.value = portraitViewport
    if (!portraitViewport) {
      rotated.value = false
      return
    }
    if (manualRotate !== null) {
      rotated.value = manualRotate
      return
    }
    const video = player.value
    if (video?.videoWidth && video.videoHeight) {
      rotated.value = video.videoWidth > video.videoHeight
    } else {
      rotated.value = true
    }
  }
  function orient() {
    if (webFullscreen.value) {
      updateWebRotation()
      return
    }
    const video = player.value
    if (!automatic || !video?.videoWidth || !video.videoHeight) return
    const { videoWidth: w, videoHeight: h } = video
    lock(w === h ? currentDirection() : w > h ? 'landscape' : 'portrait')
  }
  function toggleOrientation() {
    if (webFullscreen.value) {
      manualRotate = !rotated.value
      updateWebRotation()
      flash(rotated.value ? '已切换横屏' : '已切换竖屏')
      wake()
      return
    }
    automatic = false
    if (locked.value) {
      unlock()
      flash('已解除方向锁定')
    } else lock(currentDirection())
    wake()
  }

  function changed() {
    if (disposed) return
    refreshCapabilities()
    const elFull = element() === screen.value
    if (elFull || native) webFullscreen.value = false
    fullscreen.value = native || webFullscreen.value || elFull
    if (!fullscreen.value) {
      manualRotate = null
      rotated.value = false
      canRotate.value = false
    }
    if (!fullscreen.value || native || webFullscreen.value) {
      automatic = true
      unlock()
    } else orient()
    if (webFullscreen.value) updateWebRotation()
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
    if (webFullscreen.value) {
      webFullscreen.value = false
      manualRotate = null
      changed()
      return
    }
    if (native || el?.webkitDisplayingFullscreen) {
      el?.webkitExitFullscreen?.()
    } else if (element() === screen.value) {
      const leave = document.exitFullscreen || document.webkitExitFullscreen
      await leave?.call(document)
    }
    changed()
  }
  function enterWebFullscreen() {
    webFullscreen.value = true
    manualRotate = null
    changed()
    try { window.scrollTo(0, 1) } catch { /* Ignore scroll restrictions. */ }
  }
  function enterNative() {
    const el = player.value
    if (!el?.webkitEnterFullscreen || el.webkitSupportsFullscreen === false) {
      flash('当前浏览器不支持系统原生全屏')
      return
    }
    if (webFullscreen.value) {
      webFullscreen.value = false
      manualRotate = null
      changed()
    }
    try {
      el.webkitEnterFullscreen()
    } catch {
      flash('无法启动系统原生全屏')
    }
  }
  async function full() {
    if (pending || disposed) return
    pending = true
    try {
      if (fullscreen.value) {
        await exit()
        return
      }
      const root = screen.value
      if (supportsElementFullscreen()) {
        const request = root.requestFullscreen || root.webkitRequestFullscreen
        try {
          if (root.requestFullscreen) await request.call(root, { navigationUI: 'hide' })
          else await request.call(root)
          if (disposed && element() === root) {
            const leave = document.exitFullscreen || document.webkitExitFullscreen
            await leave?.call(document)
          } else changed()
          return
        } catch {
          // Fall back to CSS web fullscreen if the browser rejects Fullscreen API.
        }
      }
      enterWebFullscreen()
    } finally {
      pending = false
      if (!disposed) wake()
    }
  }

  onMounted(() => {
    refreshCapabilities()
    document.addEventListener('fullscreenchange', changed)
    document.addEventListener('webkitfullscreenchange', changed)
    player.value.addEventListener('webkitbeginfullscreen', beginNative)
    player.value.addEventListener('webkitendfullscreen', endNative)
    player.value.addEventListener('loadedmetadata', orient)
    player.value.addEventListener('resize', orient)
    window.addEventListener('resize', updateWebRotation)
    window.addEventListener('orientationchange', updateWebRotation)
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
    window.removeEventListener('resize', updateWebRotation)
    window.removeEventListener('orientationchange', updateWebRotation)
    window.removeEventListener('pagehide', unlock)
    window.removeEventListener('pageshow', changed)
    unlock()
    if (fullscreen.value && !webFullscreen.value) exit().catch(() => {})
  })
  return {
    fullscreen, webFullscreen, rotated, canRotate, canNative,
    full, enterNative, canLock, locked, locking, toggleOrientation,
  }
}
