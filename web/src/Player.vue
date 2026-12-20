<script setup>
import { ref, computed, watch, onMounted, onBeforeUnmount, nextTick } from 'vue'
import { ArrowLeft, Play, Pause, RotateCw, RotateCcw, Volume2, VolumeX, Maximize, Minimize, LoaderCircle, VideoOff, Captions, AudioLines, ListVideo, SkipForward, SkipBack, ChevronRight } from '@lucide/vue'
import { api, route, time, notify, back, cover } from './state'
import { useStream } from './useStream'
import { useGestures } from './useGestures'
import { initialQueue, shuffled } from './queue'
import PlayerMenu from './PlayerMenu.vue'

const { id, query } = route.value
const item = ref()
const info = ref({ audio: [], subtitles: [] })
const caps = ref({})
const screen = ref()
const player = ref()
const visible = ref(true)
const muted = ref(false)
const fullscreen = ref(false)
const duration = ref(0)
const position = ref(0)
const dragging = ref(null)
const hoverTime = ref(null)
const previewAt = ref(null)
const menu = ref('')
const speed = ref(1)
const subtitle = ref(null)
const offset = ref(0)
const track = ref()
const captions = ref('')
const pictureGap = ref(0)
let nativeFull = false
const autoplay = ref(localStorage.getItem('autoNext') !== 'off')
const order = ref([])
const random = ref(false)
const index = ref(0)
const countdown = ref(0)
const next = computed(() => order.value[index.value + 1])
const current = computed(() => dragging.value ?? position.value)
const preview = computed(() => dragging.value ?? hoverTime.value)
const stream = useStream(player, item, info, caps, speed)
const { quality, selectedAudio, actual, loaded, paused, buffering, error } = stream
const show = computed(() => !menu.value && (visible.value || paused.value || preview.value !== null || !!error.value))
const subUrl = computed(() => '/api/videos/' + item.value?.id + '/subtitles/' + subtitle.value + '?offset=' + offset.value)

let timer, interval, previewTimer, counter, ticket = 0
let last = '', saveQueue = Promise.resolve(), normal = []
function save() {
  const el = player.value
  if ((!stream.hasPlayed() && !last) || !item.value || !el || !loaded.value || el.error || !duration.value) return
  const state = { position: Math.min(el.currentTime, duration.value), duration: duration.value, ended: el.ended }
  const path = 'videos/' + item.value.id + '/progress'
  const key = path + '/' + state.position.toFixed(2) + '/' + state.ended
  if (key === last) return
  last = key
  saveQueue = saveQueue.then(() => api(path, 'POST', state))
    .catch(() => { last = ''; notify('进度保存失败，请检查主机连接') })
  return saveQueue
}
function wake() {
  visible.value = true
  clearTimeout(timer)
  timer = setTimeout(() => { visible.value = false }, 3000)
}
function tap() {
  if (paused.value) toggle()
  else if (visible.value) visible.value = false
  else wake()
}
function toggle() {
  const el = player.value
  if (!el || !loaded.value) return
  if (el.paused) stream.play()
  else el.pause()
  wake()
}
function playing() {
  stopNext()
  stream.markPlaying()
  report()
  wake()
}
function onPause() {
  if (!player.value?.paused) return
  stream.markPaused()
  save()
  report()
}
async function report() {
  if (!loaded.value || !item.value || !duration.value || !player.value) return
  const videoId = item.value.id
  try {
    await api('videos/' + videoId + '/activity', 'POST', {
      position: Math.min(player.value.currentTime, duration.value), duration: duration.value,
      mode: actual.value, paused: player.value.paused,
    })
  } catch (e) {
    if (e.message === '内容已移除或不存在' && item.value?.id === videoId) {
      stream.detach()
      error.value = '内容不可用或媒体库权限已变更'
    }
  }
}
function onTime() {
  const el = player.value
  if (!el || !loaded.value) return
  position.value = el.currentTime
  if (Number.isFinite(el.duration) && el.duration > 0) duration.value = el.duration
}
function seek(at) {
  stopNext()
  if (loaded.value && player.value && duration.value) {
    player.value.currentTime = Math.max(0, Math.min(at, duration.value))
    position.value = player.value.currentTime
  }
  dragging.value = null
  hoverTime.value = null
  wake()
}
function hover(e) {
  if (e.pointerType !== 'mouse' || dragging.value !== null) return
  const rect = e.currentTarget.getBoundingClientRect()
  hoverTime.value = duration.value * Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width))
}
watch(preview, value => {
  if (value === null) {
    clearTimeout(previewTimer)
    previewAt.value = previewTimer = null
    return
  }
  if (!caps.value.preview || previewTimer) return
  previewTimer = setTimeout(() => {
    previewTimer = null
    if (preview.value !== null) previewAt.value = Math.floor(preview.value / 2) * 2
  }, previewAt.value === null ? 75 : 240)
})
const { begin, move, end, reset, flash, hint } = useGestures({ player, speed, position, duration, dragging, seek, toggle, tap, wake, loaded })
function onFull() { fullscreen.value = !!document.fullscreenElement }
async function full() {
  try {
    if (document.fullscreenElement) await document.exitFullscreen()
    else if (screen.value.requestFullscreen) {
      await screen.value.requestFullscreen()
      if (matchMedia('(pointer: coarse)').matches && player.value.videoWidth > player.value.videoHeight) {
        try { await window.screen.orientation.lock('landscape') } catch { /* optional browser support */ }
      }
    } else if (player.value.webkitEnterFullscreen) player.value.webkitEnterFullscreen()
    else throw new Error()
  } catch { flash('浏览器未允许全屏，可尝试横屏观看') }
  wake()
}

function closeMenu() { menu.value = ''; wake() }
function openMenu(name) {
  stopNext()
  hoverTime.value = null
  hint.value = ''
  menu.value = name
}
function measureVideo() {
  const el = player.value
  if (!el?.videoWidth) return
  const h = el.clientWidth * el.videoHeight / el.videoWidth
  pictureGap.value = Math.max(0, (el.clientHeight - h) / 2)
}
const observer = new ResizeObserver(measureVideo)
function showCaptions() {
  const cues = track.value?.track.activeCues
  captions.value = !nativeFull && cues ? Array.from(cues, cue =>
    cue.getCueAsHTML ? cue.getCueAsHTML().textContent : cue.text).join('\n') : ''
}
function activateTrack() {
  if (track.value) {
    const textTrack = track.value.track
    textTrack.mode = nativeFull ? 'showing' : 'hidden'
    textTrack.oncuechange = showCaptions
  }
  showCaptions()
}
function setNative(value) { nativeFull = value; activateTrack() }
watch(subUrl, () => { captions.value = '' })
watch(loaded, ready => {
  if (ready) { measureVideo(); activateTrack() }
})
function select(value) {
  const tab = menu.value
  closeMenu()
  if (tab === 'list') {
    if (value !== index.value) jump(value)
  } else if (tab === 'speed') {
    speed.value = value
    player.value.playbackRate = value
    flash('播放速度 ' + value + '×')
  } else if (tab === 'subs') {
    subtitle.value = value
    offset.value = 0
  } else {
    const start = loaded.value ? player.value.currentTime : position.value
    const resume = !paused.value || !!error.value
    save()
    if (tab === 'audio') {
      selectedAudio.value = value
      if (quality.value === 'original') quality.value = 'auto'
    }
    if (tab === 'quality') {
      quality.value = value
      if (value === 'original') selectedAudio.value = (info.value.audio.find(t => t.default) || info.value.audio[0])?.id ?? -1
    }
    stream.open(start, resume)
  }
}
function shuffle() {
  random.value = !random.value
  order.value = random.value ? [item.value, ...shuffled(normal.filter(v => v.id !== item.value.id))] : normal
  index.value = order.value.findIndex(v => v.id === item.value.id)
}
function toggleAutoplay() {
  autoplay.value = !autoplay.value
  localStorage.setItem('autoNext', autoplay.value ? 'on' : 'off')
}
function stopNext() {
  clearInterval(counter)
  countdown.value = 0
}
function ended() {
  onTime()
  onPause()
  stopNext()
  if (!autoplay.value || !next.value) return
  closeMenu()
  countdown.value = 5
  counter = setInterval(() => {
    if (--countdown.value === 0) jump(index.value + 1)
  }, 1000)
}

async function openVideo(videoId, initial = false) {
  const request = ++ticket
  stopNext()
  reset()
  menu.value = ''
  stream.detach()
  subtitle.value = null
  hoverTime.value = null
  offset.value = 0
  position.value = 0
  duration.value = 0
  error.value = ''
  buffering.value = true
  item.value = null
  last = ''
  try {
    const [detail, data] = await Promise.all([api('videos/' + videoId), api('videos/' + videoId + '/playback')])
    if (request !== ticket) return
    info.value = data.info
    caps.value = data.capabilities
    item.value = detail.item
    duration.value = info.value.duration || item.value.duration
    selectedAudio.value = (info.value.audio.find(t => t.default) || info.value.audio[0])?.id ?? -1
    position.value = initial && !query.has('start') && !item.value.ended ? item.value.position : 0
    await nextTick()
    if (request !== ticket) return
    stream.open(position.value, true)
    if (initial) {
      const list = await initialQueue(detail.item, query.has('list'))
      if (request !== ticket) return
      normal = list.items
      order.value = list.order
      random.value = list.random
      index.value = Math.max(0, order.value.findIndex(v => v.id === videoId))
      if (query.has('list')) autoplay.value = true
    }
  } catch (e) {
    if (request !== ticket) return
    if (item.value) { flash('播放列表暂不可用'); return }
    buffering.value = false
    error.value = e.message
  }
}
function jump(to) {
  const target = order.value[to]
  if (!target) return
  save()
  index.value = to
  history.replaceState(history.state, '', '#play/' + target.id)
  openVideo(target.id)
}
function keyboard(event) {
  if (event.key === 'Escape' && menu.value) { closeMenu(); return }
  if (menu.value || event.target.tagName === 'BUTTON' && event.code === 'Space') return
  const events = {
    Space: toggle, ArrowLeft: () => seek(position.value - 10), ArrowRight: () => seek(position.value + 10),
    KeyF: full, KeyC: () => openMenu('subs'), KeyN: () => jump(index.value + 1), Escape: () => { if (!fullscreen.value) leave() },
  }
  if (events[event.code]) { event.preventDefault(); events[event.code]() }
}
async function leave() {
  if (document.fullscreenElement) await document.exitFullscreen().catch(() => {})
  player.value?.pause()
  save()
  await Promise.race([saveQueue, new Promise(resolve => setTimeout(resolve, 450))])
  back('item/' + (item.value?.id || id))
}
onMounted(() => {
  observer.observe(player.value)
  window.addEventListener('keydown', keyboard)
  window.addEventListener('pagehide', save)
  document.addEventListener('visibilitychange', save)
  document.addEventListener('fullscreenchange', onFull)
  interval = setInterval(() => { save(); report() }, 5000)
  openVideo(id, true)
})
onBeforeUnmount(() => {
  observer.disconnect()
  ticket++
  save()
  stopNext()
  clearInterval(interval)
  clearTimeout(timer)
  clearTimeout(previewTimer)
  window.removeEventListener('keydown', keyboard)
  window.removeEventListener('pagehide', save)
  document.removeEventListener('visibilitychange', save)
  document.removeEventListener('fullscreenchange', onFull)
  api('idle', 'POST').catch(() => {})
  stream.detach()
})
</script>

<template>
  <main ref="screen" class="player" :class="{ hidden: !show }" @pointermove="e => e.pointerType === 'mouse' && wake()">
    <video ref="player" playsinline preload="auto" :poster="item?.cover ? cover(item) : undefined"
      @playing="playing" @timeupdate="onTime" @pause="onPause" @ended="ended" @resize="measureVideo"
      @webkitbeginfullscreen="setNative(true)" @webkitendfullscreen="setNative(false)"
      @waiting="buffering = true" @canplay="buffering = false" @volumechange="muted = player.muted" @seeked="save"
      @pointerdown="begin" @pointermove="move" @pointerup="end" @pointercancel="reset" @contextmenu.prevent>
      <track v-if="item && subtitle !== null" ref="track" :key="subUrl" kind="subtitles" default
             :src="subUrl" label="LanPlayer" @load="activateTrack" @error="flash('字幕加载失败')">
    </video>
    <div v-if="captions && !error && !menu && subtitle !== null" class="live-caption"
      :style="{ '--letterbox': pictureGap + 'px' }"><span>{{ captions }}</span></div>
    <header class="player-top controls flex">
      <button class="icon" aria-label="返回" @click="leave"><ArrowLeft /></button>
      <h2 class="grow truncate">{{ item?.title }}</h2>
      <span v-if="actual" class="badge">{{ actual }}</span>
    </header>
    <section v-if="error" class="play-error">
      <VideoOff :size="38" /><h2>无法播放</h2><p>{{ error }}</p>
      <div class="flex">
        <button v-if="item" class="btn primary" @click="openMenu('quality')">切换画质</button>
        <button v-if="next" class="btn" @click="jump(index + 1)">下一个</button>
        <button class="btn" @click="leave">返回</button>
      </div>
    </section>
    <section v-else-if="countdown && next" class="next-card">
      <small>{{ random ? '随机播放' : '即将播放' }} · {{ countdown }} 秒后</small>
      <h2 class="truncate">{{ next.title }}</h2>
      <div class="flex">
        <button class="btn small" @click="stopNext">取消</button>
        <button class="btn primary small" @click="jump(index + 1)">立即播放 <ChevronRight /></button>
      </div>
    </section>
    <LoaderCircle v-else-if="!item || buffering" :size="42" class="spin" />
    <div v-else class="play-center controls flex">
      <button aria-label="后退 10 秒" @click="seek(position - 10)"><RotateCcw /><span>10</span></button>
      <button class="toggle" :aria-label="paused ? '播放' : '暂停'" @click="toggle">
        <Play v-if="paused" fill="currentColor" /><Pause v-else fill="currentColor" />
      </button>
      <button aria-label="前进 10 秒" @click="seek(position + 10)"><RotateCw /><span>10</span></button>
    </div>
    <span v-if="hint" class="gesture-hint">{{ hint }}</span>
    <footer v-if="item && !error" class="player-bottom controls" @pointerdown="wake">
      <div class="timeline">
        <div v-if="preview !== null" class="preview" :style="{ left: 'clamp(80px, ' + (preview / (duration || 1) * 100) + '%, 100% - 80px)' }">
          <img v-if="previewAt !== null" :src="'/api/videos/' + item.id + '/preview?at=' + previewAt"
               alt="" @load="$event.target.hidden = false" @error="$event.target.hidden = true">
          <span>{{ time(preview) }}</span>
        </div>
        <input type="range" aria-label="播放进度" :value="current" :max="duration || 1" min="0" step="0.05"
          :style="{ '--played': current / (duration || 1) * 100 + '%' }" :disabled="!loaded"
          @input="dragging = Number($event.target.value)" @change="seek(Number($event.target.value))"
          @pointermove="hover" @pointerleave="hoverTime = null" @pointercancel="dragging = null">
      </div>
      <div class="flex control-row">
        <span class="progress-time">{{ time(current) }} <span class="muted"> / {{ time(duration) }}</span></span>
        <button class="icon volume" :aria-label="muted ? '取消静音' : '静音'" @click="player.muted = !player.muted">
          <VolumeX v-if="muted" /><Volume2 v-else />
        </button>
        <button v-if="order.length > 1" :disabled="!index" class="icon previous" aria-label="上一个" @click="jump(index - 1)"><SkipBack /></button>
        <button v-if="order.length > 1" :disabled="!next" class="icon" aria-label="下一个" @click="jump(index + 1)"><SkipForward /></button>
        <div class="grow"></div>
        <button class="text-control" aria-label="播放速度" @click="openMenu('speed')">{{ speed === 1 ? '倍速' : speed + '×' }}</button>
        <button class="text-control" aria-label="画质" @click="openMenu('quality')">{{ quality === 'auto' ? '自动' : quality === 'original' ? '原画' : quality + 'P' }}</button>
        <button class="icon" aria-label="音轨" title="音轨" @click="openMenu('audio')"><AudioLines /></button>
        <button class="icon" :class="{ accent: subtitle !== null }" aria-label="字幕" title="字幕" @click="openMenu('subs')"><Captions /></button>
        <button class="icon" aria-label="播放列表" title="播放列表" @click="openMenu('list')"><ListVideo /></button>
        <button class="icon" :aria-label="fullscreen ? '退出全屏' : '全屏'" @click="full">
          <Minimize v-if="fullscreen" /><Maximize v-else />
        </button>
      </div>
    </footer>
    <PlayerMenu v-if="menu" :tab="menu" :info="info" :caps="caps" :quality="quality" :speed="speed" :actual="actual"
      :selected-audio="selectedAudio" :subtitle="subtitle" :offset="offset" :autoplay="autoplay" :random="random"
      :list="order" :index="index" @select="select" @close="closeMenu" @shuffle="shuffle" @delay="offset = $event" @toggle-autoplay="toggleAutoplay" />
  </main>
</template>
