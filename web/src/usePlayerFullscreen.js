import { onBeforeUnmount, onMounted, ref } from 'vue'

// Keep the wrapper (including our controls and captions) in fullscreen whenever possible.
// A native video presentation has its own controls and needs a visible text track.
export function usePlayerFullscreen({ screen, player, setNative, wake, flash }) {
  const fullscreen = ref(false)
  const fill = ref(false)
  let native = false
  let locking = false
  let locked = false
  let disposed = false
  let pending = false
  const element = () => document.fullscreenElement || document.webkitFullscreenElement

  function unlock() {
    if (!locked) return
    locked = false
    try { window.screen.orientation.unlock() } catch { /* already unlocked by the browser */ }
  }
  async function orient() {
    const video = player.value
    const landscape = video && video.videoWidth > video.videoHeight
    if (!fullscreen.value || native || !landscape || disposed) {
      unlock()
      return
    }
    if (locked || locking || !matchMedia('(pointer: coarse)').matches || !window.screen.orientation?.lock) return
    locking = true
    try {
      await window.screen.orientation.lock('landscape')
      locked = true
      if (disposed || !fullscreen.value || native || video.videoWidth <= video.videoHeight) unlock()
    } catch { /* Keep the current orientation when locking is unavailable. */ }
    finally { locking = false }
  }

  function changed() {
    if (disposed) return
    fullscreen.value = native || element() === screen.value
    if (!fullscreen.value) fill.value = false
    orient()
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
  })
  onBeforeUnmount(() => {
    disposed = true
    document.removeEventListener('fullscreenchange', changed)
    document.removeEventListener('webkitfullscreenchange', changed)
    player.value.removeEventListener('webkitbeginfullscreen', beginNative)
    player.value.removeEventListener('webkitendfullscreen', endNative)
    player.value.removeEventListener('loadedmetadata', orient)
    unlock()
    if (fullscreen.value) exit().catch(() => {})
  })
  return { fullscreen, fill, full, toggleFit }
}
