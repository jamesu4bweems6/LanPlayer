import { ref } from 'vue'

export const qualityOptions = [
  ['auto', '自动', '优先原画，按浏览器兼容性切换'],
  ['original', '原画', '直接播放源文件，保留原始码率'],
  ['1080', '1080P', '约 6 Mbps'],
  ['720', '720P', '约 3.2 Mbps'],
  ['480', '480P', '约 1.5 Mbps'],
  ['360', '360P', '约 850 Kbps'],
]

function canDirect(el, item, info) {
  const ext = item.file.split('.').pop().toLowerCase()
  if (!info.video) return true
  if (ext === 'webm') return !!el.canPlayType('video/webm')
  if (!['mp4', 'm4v', 'mov'].includes(ext)) return false
  const codec = { h264: 'avc1.42E01E', hevc: 'hvc1.1.6.L93.B0', av1: 'av01.0.05M.08', vp9: 'vp09.00.10.08' }[info.video]
  const audio = info.audio.find(t => t.default) || info.audio[0]
  if (audio && !['aac', 'mp3', 'alac'].includes(audio.codec)) return false
  return codec && !!el.canPlayType('video/mp4; codecs="' + codec + '"')
}

export function useStream(player, item, info, capabilities, speed) {
  const quality = ref('auto')
  const selectedAudio = ref(-1)
  const actual = ref('')
  const loaded = ref(false)
  const paused = ref(true)
  const buffering = ref(false)
  const error = ref('')
  let generation = 0, hls, desired, remaining, watchdog, started = false

  function detach() {
    generation++
    clearTimeout(watchdog)
    loaded.value = false
    started = false
    const el = player.value
    if (!el) return
    el.onerror = el.onloadedmetadata = null
    hls?.destroy()
    hls = null
    el.pause()
    el.removeAttribute('src')
    el.load()
    buffering.value = false
  }
  function fallback() {
    if (loaded.value && player.value.currentTime > 0) {
      desired.at = player.value.currentTime
      desired.play = !paused.value
    }
    if (remaining.length) {
      run(remaining.shift())
      return
    }
    detach()
    paused.value = true
    error.value = quality.value === 'original'
      ? '浏览器无法直接解码这个文件，请选择自动或较低画质。'
      : '没有可用的视频流。请检查文件和主机上的 FFmpeg，或尝试其他画质。'
  }
  function markPlaying() {
    if (!loaded.value) return
    started = true
    paused.value = false
    buffering.value = false
    clearTimeout(watchdog)
  }
  function markPaused() {
    if (!loaded.value) return
    paused.value = true
    buffering.value = false
  }
  async function play() {
    const el = player.value
    if (!el) return
    const current = generation
    el.playbackRate = speed.value
    try { await el.play() }
    catch (e) {
      if (current !== generation || e.name === 'AbortError') return
      if (e.name === 'NotAllowedError') {
        paused.value = true
        buffering.value = false
        clearTimeout(watchdog)
      } else if (!el.error) fallback()
    }
  }
  async function run(mode) {
    detach()
    const current = generation
    const el = player.value
    if (!el) return
    const direct = mode === 'direct'
    actual.value = direct ? '原画' : mode === 'copy' ? '原画 · 转封装' : mode + 'P'
    const root = '/api/videos/' + item.value.id
    const url = direct ? root + '/stream' : root + '/hls/index.m3u8?quality=' + mode + '&audio=' + selectedAudio.value
    buffering.value = true
    error.value = ''
    paused.value = !desired.play
    const fail = () => { if (current === generation) fallback() }
    watchdog = setTimeout(fail, direct ? 15000 : 45000)
    el.onerror = fail
    el.onloadedmetadata = () => {
      if (current !== generation || loaded.value) return
      clearTimeout(watchdog)
      const d = Number.isFinite(el.duration) ? el.duration : info.value.duration
      if (desired.at > 0 && desired.at < d) el.currentTime = desired.at
      el.playbackRate = speed.value
      loaded.value = true
      if (desired.play) play()
      else { paused.value = true; buffering.value = false }
    }
    if (direct || el.canPlayType('application/vnd.apple.mpegurl') && /iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent)) {
      el.src = url
      el.load()
      return
    }
    try {
      const { default: Hls } = await import('hls.js/light')
      if (current !== generation) return
      if (!Hls.isSupported()) {
        if (el.canPlayType('application/vnd.apple.mpegurl')) { el.src = url; el.load() }
        else fail()
        return
      }
      hls = new Hls({
        enableWorker: false, startPosition: desired.at, maxBufferLength: 18, maxMaxBufferLength: 30,
        backBufferLength: 16, maxBufferSize: 24 * 1024 * 1024,
      })
      hls.on(Hls.Events.ERROR, (_, data) => {
        if (data.fatal || (data.response?.code >= 400 && data.response?.code < 500)) fail()
      })
      hls.attachMedia(el)
      hls.loadSource(url)
    } catch { fail() }
  }

  function open(at, resume) {
    const m = info.value
    const cap = capabilities.value
    const primary = m.audio.find(t => t.default) || m.audio[0]
    const otherTrack = selectedAudio.value !== (primary?.id ?? -1)
    const canConvert = !!(cap.encoder || cap.probing)
    const compatible = item.value.height > 720 ? '1080' : '720'
    const modes = []
    if (quality.value === 'original' && !otherTrack) modes.push('direct')
    else if (!['auto', 'original'].includes(quality.value)) modes.push(quality.value)
    else {
      if (!otherTrack && canDirect(player.value, item.value, m)) modes.push('direct')
      if (cap.remux && m.video === 'h264' && m.duration > 0) modes.push('copy')
      if (canConvert && m.duration > 0) modes.push(compatible)
      if (!modes.length && !otherTrack) modes.push('direct')
    }
    desired = { at: Math.max(0, at || 0), play: resume }
    remaining = modes
    if (remaining.length) run(remaining.shift())
    else fallback()
  }
  return { quality, selectedAudio, actual, loaded, paused, buffering, error, open, detach, markPlaying, markPaused, play,
    hasPlayed: () => started }
}
