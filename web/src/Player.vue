<script setup>
import { ref, computed, watch, onMounted, onBeforeUnmount, nextTick } from 'vue'
import { ArrowLeft, Play, Pause, RotateCw, RotateCcw, Volume2, VolumeX, Maximize, Minimize, LoaderCircle, VideoOff, Captions, AudioLines, ListVideo, SkipForward, SkipBack, ChevronRight, Expand, Shrink, Lock, LockOpen } from '@lucide/vue'
import { api, app, route, time, notify, back, cover } from './state'
import { useStream } from './useStream'
import { useGestures } from './useGestures'
import { initialQueue, shuffled } from './queue'
import PlayerMenu from './PlayerMenu.vue'
import PlayerTimeline from './PlayerTimeline.vue'
import { usePlayerFullscreen } from './usePlayerFullscreen'

const { id, query } = route.value
const item = ref()
const info = ref({ audio: [], subtitles: [] })
const caps = ref({})
const screen = ref()
const player = ref()
const visible = ref(true)
const muted = ref(false)
const duration = ref(0)
const position = ref(0)
const dragging = ref(null)
const hovering = ref(false)
const timeline = ref()
const inspecting = computed(() => hovering.value || dragging.value !== null)
const menu = ref('')
const speed = ref(1)
const subtitle = ref(null)
const offset = ref(0)
const appliedOffset = ref(0)
const subtitleSize = ref('normal')
try {
  const stored = localStorage.getItem('lanplayer.subtitleSize')
  if (['small', 'large'].includes(stored)) subtitleSize.value = stored
} catch { /* Storage can be unavailable in private mode. */ }
function resizeSubtitle(size) {
  subtitleSize.value = size
  try { localStorage.setItem('lanplayer.subtitleSize', size) } catch { /* Use the in-memory preference. */ }
}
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
const folder = computed(() => item.value?.folder?.split('/').filter(Boolean).pop())
const qualityText = computed(() => quality.value === 'auto' ? '自动' : quality.value === 'original' ? '原画' : quality.value + 'P')
const stream = useStream(player, item, info, caps, speed)
const { quality, selectedAudio, actual, loaded, paused, buffering, error } = stream
const show = computed(() => !menu.value && (visible.value || paused.value || inspecting.value || !!error.value))
const subUrl = computed(() => '/api/videos/' + item.value?.id + '/subtitles/' + subtitle.value + '?offset=' + appliedOffset.value)

let timer, interval, delayTimer, counter, ticket = 0
let last = '', saveQueue = Promise.resolve(), normal = []
function save() {
  if (!app.authenticated) return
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
  timer = setTimeout(() => {
    if (screen.value?.querySelector('.controls :focus-visible')) return
    visible.value = false
  }, 3000)
}
function pointerWake(e) {
  if (e.pointerType === 'mouse' && !menu.value && e.buttons === 0) wake()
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
  wake()
}
const { begin, move, end, reset, flash, hint } = useGestures({ player, speed, position, duration, dragging, seek, toggle, tap, wake, loaded })
const { fullscreen, fill, full, toggleFit, canLock, locked, locking, toggleOrientation } =
  usePlayerFullscreen({ screen, player, setNative, wake, flash })
const lockLabel = computed(() => locked.value ? '解锁屏幕方向' : '锁定屏幕方向')
function clearGesture() {
  timeline.value?.cancel()
  reset()
  hovering.value = false
}
watch(fullscreen, clearGesture)
watch(fill, measureVideo)
let opener
function closeMenu() {
  if (!menu.value) return
  menu.value = ''
  wake()
  const focusTarget = opener
  opener = null
  nextTick(() => focusTarget?.focus({ preventScroll: true }))
}
function openMenu(name) {
  if (!item.value || error.value && name !== 'quality') return
  stopNext()
  clearGesture()
  opener = document.activeElement?.matches(':focus-visible') ? document.activeElement : null
  menu.value = name
}
function adjustDelay(value) {
  offset.value = value
  clearTimeout(delayTimer)
  delayTimer = setTimeout(() => { appliedOffset.value = value }, 170)
}
function measureVideo() {
  const el = player.value
  if (!el?.videoWidth) return
  const h = el.clientWidth * el.videoHeight / el.videoWidth
  pictureGap.value = fill.value ? 0 : Math.max(0, (el.clientHeight - h) / 2)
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
    if (value !== subtitle.value) {
      clearTimeout(delayTimer)
      subtitle.value = value
      offset.value = appliedOffset.value = 0
      flash(value === null ? '字幕已关闭' : '字幕已开启')
    }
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
  clearGesture()
  clearTimeout(delayTimer)
  menu.value = ''
  stream.detach()
  subtitle.value = null
  offset.value = appliedOffset.value = 0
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
  if (event.altKey || event.ctrlKey || event.metaKey) return
  if (event.key === 'Escape' && menu.value) {
    event.preventDefault()
    closeMenu()
    return
  }
  if (menu.value) return
  if (event.key === 'Tab') wake()
  if (event.target.tagName === 'BUTTON' && event.code === 'Space') return
  const events = {
    Space: toggle, ArrowLeft: () => seek(position.value - 10), ArrowRight: () => seek(position.value + 10),
    KeyF: full, KeyC: () => openMenu('subs'), KeyN: () => jump(index.value + 1),
    Escape: () => { if (!fullscreen.value) leave() },
  }
  if (events[event.code]) {
    event.preventDefault()
    if (!event.repeat || event.code.startsWith('Arrow')) events[event.code]()
  }
}
async function leave() {
  if (fullscreen.value) { await full(); return }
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
  window.addEventListener('blur', clearGesture)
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
  clearTimeout(delayTimer)
  window.removeEventListener('keydown', keyboard)
  window.removeEventListener('pagehide', save)
  document.removeEventListener('visibilitychange', save)
  window.removeEventListener('blur', clearGesture)
  api('idle', 'POST').catch(() => {})
  stream.detach()
})
</script>

<template>
  <main ref="screen" class="player" :class="{ hidden: !show, fullscreen, fill, inspecting, paused }"
    aria-label="视频播放器" @pointermove="pointerWake">
    <div v-if="item?.cover" class="player-ambient" :style="{ backgroundImage: 'url(' + cover(item) + ')' }" aria-hidden="true" />
    <video ref="player" playsinline preload="auto" :poster="item?.cover ? cover(item) : undefined"
      @playing="playing" @timeupdate="onTime" @pause="onPause" @ended="ended" @resize="measureVideo"
      @waiting="buffering = true" @canplay="buffering = false" @volumechange="muted = player.muted" @seeked="save"
      @pointerdown="begin" @pointermove="move" @pointerup="end" @pointercancel="reset" @contextmenu.prevent>
      <track v-if="item && subtitle !== null" ref="track" :key="subUrl" kind="subtitles" default
             :src="subUrl" label="LanPlayer" @load="activateTrack" @error="flash('字幕加载失败')">
    </video>
    <div v-if="captions && !error && !menu && subtitle !== null" class="live-caption" :class="'caption-' + subtitleSize"
      :style="{ '--letterbox': pictureGap + 'px' }"><span>{{ captions }}</span></div>

    <header class="player-top controls" :inert="!!menu">
      <button class="player-round" aria-label="返回" :title="fullscreen ? '退出全屏' : '返回'" @click="leave"><ArrowLeft /></button>
      <div class="player-title grow">
        <small v-if="folder" class="truncate">{{ folder }}</small>
        <h2 class="truncate">{{ item?.title }}</h2>
      </div>
      <span v-if="item && actual && !error" class="badge">{{ actual }}</span>
      <button v-if="fullscreen && canLock && !error" class="player-round" :aria-label="lockLabel" :title="lockLabel"
              :aria-pressed="locked" :disabled="locking" @click="toggleOrientation">
        <Lock v-if="locked" /><LockOpen v-else />
      </button>
      <button v-if="fullscreen && !error" class="player-round" :aria-label="fill ? '显示完整画面' : '铺满屏幕'"
              :aria-pressed="fill" :title="fill ? '显示完整画面' : '铺满屏幕'" @click="toggleFit">
        <Shrink v-if="fill" /><Expand v-else />
      </button>
      <button v-if="item && !error" class="player-round volume" :aria-label="muted ? '取消静音' : '静音'"
              :title="muted ? '取消静音' : '静音'" @click="player.muted = !player.muted; wake()">
        <VolumeX v-if="muted" /><Volume2 v-else />
      </button>
    </header>

    <section v-if="error" class="play-error" :inert="!!menu">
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
    <LoaderCircle v-else-if="!item || buffering" :size="42" class="spin" aria-label="正在加载" />
    <div v-else class="play-center controls" :inert="!!menu || dragging !== null">
      <button aria-label="后退 10 秒" @click="seek(position - 10)"><RotateCcw /><span>10</span></button>
      <button class="toggle" :aria-label="paused ? '播放' : '暂停'" @click="toggle">
        <Play v-if="paused" key="play" fill="currentColor" /><Pause v-else key="pause" fill="currentColor" />
      </button>
      <button aria-label="前进 10 秒" @click="seek(position + 10)"><RotateCw /><span>10</span></button>
    </div>
    <Transition name="player-hint">
      <span v-if="hint" class="gesture-hint" role="status">{{ hint }}</span>
    </Transition>

    <footer v-if="item && !error" class="player-bottom controls" :inert="!!menu" @pointerdown="wake">
      <div class="transport" :class="{ queued: order.length > 1 }">
        <span class="progress-time"><b>{{ time(current) }}</b><span class="time-divider">/</span>{{ time(duration) }}</span>
        <div v-if="order.length > 1" class="skip-group">
          <button :disabled="!index" aria-label="上一个" title="上一个" @click="jump(index - 1)"><SkipBack /></button>
          <span>{{ index + 1 }} / {{ order.length }}</span>
          <button :disabled="!next" aria-label="下一个" title="下一个" @click="jump(index + 1)"><SkipForward /></button>
        </div>
      </div>
      <PlayerTimeline ref="timeline" :key="item.id" :video="player" :video-id="item.id"
        :position="position" :duration="duration" :enabled="loaded" :dragging="dragging" :thumbnails="caps.preview"
        @drag="dragging = $event" @hover="hovering = $event" @seek="seek" @wake="wake" />
      <div class="control-row" role="group" aria-label="播放选项">
        <button aria-label="播放速度" aria-haspopup="dialog" title="播放速度" :class="{ active: speed !== 1 }" @click="openMenu('speed')">
          <b>{{ speed }}×</b><span>倍速</span>
        </button>
        <button aria-label="画质" aria-haspopup="dialog" title="画质" @click="openMenu('quality')">
          <b>{{ qualityText }}</b><span>画质</span>
        </button>
        <button aria-label="音轨" aria-haspopup="dialog" title="音轨" @click="openMenu('audio')"><AudioLines /><span>音轨</span></button>
        <button :class="{ active: subtitle !== null }" aria-label="字幕" aria-haspopup="dialog" title="字幕" @click="openMenu('subs')">
          <Captions /><span>字幕</span>
        </button>
        <button aria-label="播放列表" aria-haspopup="dialog" title="播放列表" @click="openMenu('list')"><ListVideo /><span>列表</span></button>
        <button class="expand-control" :aria-label="fullscreen ? '退出全屏' : '全屏'" :title="fullscreen ? '退出全屏' : '全屏'" @click="full">
          <Minimize v-if="fullscreen" /><Maximize v-else /><span>{{ fullscreen ? '退出' : '全屏' }}</span>
        </button>
      </div>
    </footer>

    <Transition name="player-sheet">
      <PlayerMenu v-if="menu" :key="menu" :tab="menu" :info="info" :caps="caps" :quality="quality" :speed="speed" :actual="actual"
        :selected-audio="selectedAudio" :subtitle="subtitle" :offset="offset" :subtitle-size="subtitleSize"
        :autoplay="autoplay" :random="random" :list="order" :index="index"
        @select="select" @close="closeMenu" @shuffle="shuffle" @delay="adjustDelay"
        @size="resizeSubtitle" @toggle-autoplay="toggleAutoplay" />
    </Transition>
  </main>
</template>
