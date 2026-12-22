import { computed, ref } from 'vue'

export const qualityOptions = [
  ['auto', '自动', '优先原画，按浏览器兼容性切换'],
  ['original', '原画', '直接播放源文件，保留原始码率'],
  ['1080', '1080P', '约 6 Mbps'],
  ['720', '720P', '约 3.2 Mbps'],
  ['480', '480P', '约 1.5 Mbps'],
  ['360', '360P', '约 850 Kbps'],
]

export function canTranscode(info, caps) {
  return info.duration > 0 && (caps.probing || !!(caps.encoder && (info.video !== 'hevc' || caps.hevcDecoder)))
}

function isAppleMobile() {
  return /iPhone|iPad|iPod/.test(navigator.userAgent)
    || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
}

const mp4Types = ['mp4', 'm4v', 'mov']

function canDirect(el, ext, info, tag = info.videoTag) {
  if (!info.video) return true
  if (ext === 'webm') return info.video !== 'hevc' && !!el.canPlayType('video/webm')
  if (!mp4Types.includes(ext)) return false
  const audio = info.audio.find(t => t.default) || info.audio[0]
  if (audio && !['aac', 'mp3', 'alac'].includes(audio.codec)) return false
  const supports = codec => !!el.canPlayType('video/mp4; codecs="' + codec + '"')
  if (info.video === 'hevc') {
    if (info.videoProfile && !['Main', 'Main 10'].includes(info.videoProfile)) return false
    const profile = info.videoProfile === 'Main 10' ? '2.4' : '1.6'
    const level = info.videoLevel > 0 ? info.videoLevel : 93
    const tags = ['hvc1', 'hev1']
    return isAppleMobile() || (tags.includes(tag) ? [tag] : tags)
      .some(name => supports(`${name}.${profile}.L${level}.B0`))
  }
  const codec = { h264: 'avc1.42E01E', av1: 'av01.0.05M.08', vp9: 'vp09.00.10.08' }[info.video]
  return codec && supports(codec)
}

export function useStream(player, item, info, capabilities, speed) {
  const appleMobile = isAppleMobile()
  const ext = computed(() => item.value?.file.split('.').pop().toLowerCase())
  const hevcMP4 = computed(() => info.value.video === 'hevc' && mp4Types.includes(ext.value))
  const preference = ref('')
  const quality = computed({
    get: () => preference.value || (appleMobile && hevcMP4.value ? 'original' : 'auto'),
    set: value => { preference.value = value },
  })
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
    el.onerror = el.onloadedmetadata = el.onloadeddata = null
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
    if (info.value.video === 'hevc') {
      if (quality.value === 'original') {
        error.value = '此设备无法播放该视频的 HEVC 原画，未进行转码。'
        if (info.value.videoTag === 'hev1' && !capabilities.value.remux) {
          error.value += '请检查主机和账户的转封装权限。'
        }
      } else if (!canTranscode(info.value, capabilities.value)) {
        error.value = '此设备无法直放 HEVC（H.265），主机解码也不可用。请检查转码权限、视频时长和主机上的 FFmpeg。'
      } else {
        error.value = '主机解码 HEVC（H.265）失败。请尝试降低画质，或在管理后台选择 CPU 软件解码。'
      }
      return
    }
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
    const direct = mode === 'direct' || mode === 'hvc1'
    const hevc = info.value.video === 'hevc'
    actual.value = direct ? '原画' : mode === 'copy' ? '原画 · 转封装' : mode + 'P'
    if (hevc) actual.value = (direct ? 'HEVC · ' : '主机解码 · ') + actual.value
    if (mode === 'hvc1') actual.value += ' · hvc1'
    const root = '/api/videos/' + item.value.id
    const url = direct ? root + (mode === 'hvc1' ? '/hvc1.mp4' : '/stream')
      : root + '/hls/index.m3u8?quality=' + mode + '&audio=' + selectedAudio.value
    buffering.value = true
    error.value = ''
    paused.value = !desired.play
    const fail = () => { if (current === generation) fallback() }
    watchdog = setTimeout(fail, direct ? 15000 : 45000)
    el.onerror = fail
    // Some devices accept an HEVC MP4 but load only its audio track.
    if (direct && hevc) {
      el.onloadeddata = () => {
        if (current !== generation) return
        if (!el.videoWidth || !el.videoHeight) fail()
        else clearTimeout(watchdog)
      }
    }
    el.onloadedmetadata = () => {
      if (current !== generation || loaded.value) return
      if (!direct || !hevc) clearTimeout(watchdog)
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
    const canConvert = canTranscode(m, cap)
    const compatible = item.value.height > 720 ? '1080' : '720'
    const modes = []
    if (!canConvert && !['auto', 'original'].includes(quality.value)) quality.value = 'auto'
    if (!['auto', 'original'].includes(quality.value)) modes.push(quality.value)
    else {
      const original = quality.value === 'original'
      if (!otherTrack) {
        if (original || canDirect(player.value, ext.value, m)) modes.push('direct')
        if (cap.remux && hevcMP4.value && m.videoTag === 'hev1') {
          // Both URLs serve the original samples. Prefer hvc1 on Apple mobile.
          if (appleMobile) modes.unshift('hvc1')
          else if (original || canDirect(player.value, ext.value, m, 'hvc1')) modes.push('hvc1')
        }
      }
      if (!original) {
        if (cap.remux && m.video === 'h264' && m.duration > 0) modes.push('copy')
        if (canConvert) modes.push(compatible)
      }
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
