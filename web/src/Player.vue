<script setup>
import { ref, computed, onMounted, onBeforeUnmount } from 'vue'
import { ArrowLeft, Play, Pause, RotateCw, RotateCcw, Volume2, VolumeX, Maximize, Minimize, LoaderCircle, VideoOff } from '@lucide/vue'
import { api, route, time, notify, back, cover } from './state'

const { id, query } = route.value
const item = ref()
const screen = ref()
const player = ref()
const error = ref('')
const visible = ref(true)
const paused = ref(true)
const muted = ref(false)
const fullscreen = ref(false)
const buffering = ref(false)
const duration = ref(0)
const position = ref(0)
const dragging = ref(null)
const current = computed(() => dragging.value ?? position.value)
const show = computed(() => visible.value || paused.value || dragging.value !== null || !!error.value)
let timer, interval, hasPlayed = false, loaded = false, last = '', saveQueue = Promise.resolve()

function save() {
  const el = player.value
  if (!hasPlayed || !el || !loaded || el.error || !Number.isFinite(el.duration) || !el.duration) return
  const state = { position: el.currentTime, duration: el.duration, ended: el.ended }
  const key = state.position.toFixed(2) + '/' + state.ended
  if (key === last) return
  last = key
  saveQueue = saveQueue.then(() => api('videos/' + id + '/progress', 'POST', state))
    .catch(() => { last = ''; notify('进度保存失败，请检查主机连接') })
  return saveQueue
}
function wake() {
  visible.value = true
  clearTimeout(timer)
  timer = setTimeout(() => { visible.value = false }, 3000)
}
function tap() {
  if (paused.value) { toggle(); return }
  if (visible.value) visible.value = false
  else wake()
}
async function toggle() {
  const el = player.value
  if (!el) return
  if (el.paused) {
    try { await el.play() }
    catch { paused.value = true; buffering.value = false }
  } else el.pause()
  wake()
}
function ready() {
  const el = player.value
  if (!el) return
  duration.value = Number.isFinite(el.duration) ? el.duration : 0
  if (!loaded && !item.value.ended && item.value.position >= 1 && !query.has('start') && item.value.position < duration.value) {
    el.currentTime = item.value.position
  }
  loaded = true
  if (el.paused) toggle()
}
function playing() {
  hasPlayed = true
  paused.value = false
  buffering.value = false
  wake()
}
function onPause() { paused.value = true; buffering.value = false; save() }
function onTime() {
  const el = player.value
  if (!el) return
  position.value = el.currentTime
  if (Number.isFinite(el.duration)) duration.value = el.duration
}
function seek(at) {
  if (player.value && duration.value) {
    player.value.currentTime = Math.max(0, Math.min(at, duration.value))
    position.value = player.value.currentTime
  }
  dragging.value = null
  wake()
}
function onError() {
  const code = player.value?.error?.code
  error.value = code === 2 ? '视频读取中断，请检查主机连接。' :
    '浏览器无法播放此视频，请确认原文件存在且编码兼容。当前版本仅支持原画直放，建议使用 H.264 + AAC 的 MP4 视频。'
  buffering.value = false
}
function onFull() { fullscreen.value = !!document.fullscreenElement }
async function full() {
  try {
    if (document.fullscreenElement) await document.exitFullscreen()
    else if (screen.value.requestFullscreen) await screen.value.requestFullscreen()
    else if (player.value.webkitEnterFullscreen) player.value.webkitEnterFullscreen()
    else throw new Error()
  } catch { notify('浏览器未允许全屏，可尝试横屏观看') }
  wake()
}
function keyboard(event) {
  if (event.target.tagName === 'BUTTON' && event.code === 'Space') return
  const events = {
    Space: toggle, ArrowLeft: () => seek(position.value - 10), ArrowRight: () => seek(position.value + 10),
    KeyF: full, Escape: () => { if (!fullscreen.value) leave() },
  }
  if (events[event.code]) { event.preventDefault(); events[event.code]() }
}
async function leave() {
  if (document.fullscreenElement) await document.exitFullscreen().catch(() => {})
  player.value?.pause()
  save()
  await Promise.race([saveQueue, new Promise(resolve => setTimeout(resolve, 450))])
  back('item/' + id)
}
onMounted(async () => {
  window.addEventListener('keydown', keyboard)
  window.addEventListener('pagehide', save)
  document.addEventListener('visibilitychange', save)
  document.addEventListener('fullscreenchange', onFull)
  interval = setInterval(save, 5000)
  try { item.value = (await api('videos/' + id)).item }
  catch (e) { error.value = e.message }
})
onBeforeUnmount(() => {
  save()
  clearInterval(interval)
  clearTimeout(timer)
  window.removeEventListener('keydown', keyboard)
  window.removeEventListener('pagehide', save)
  document.removeEventListener('visibilitychange', save)
  document.removeEventListener('fullscreenchange', onFull)
  const el = player.value
  if (el) { el.pause(); el.removeAttribute('src'); el.load() }
})
</script>

<template>
  <main ref="screen" class="player" :class="{ hidden: !show }" @pointermove="e => e.pointerType === 'mouse' && wake()">
    <video v-if="item" ref="player" :src="'/api/videos/' + id + '/stream'" playsinline preload="auto"
      :poster="item.cover ? cover(item) : undefined" @loadedmetadata="ready" @playing="playing"
      @timeupdate="onTime" @pause="onPause" @ended="onPause" @waiting="buffering = true" @canplay="buffering = false"
      @volumechange="muted = player.muted" @seeked="save" @error="onError" @click="tap" />
    <header class="player-top controls flex">
      <button class="icon" aria-label="返回" @click="leave"><ArrowLeft /></button>
      <h2 class="grow truncate">{{ item?.title }}</h2>
      <span class="badge">原画</span>
    </header>
    <section v-if="error" class="play-error">
      <VideoOff :size="42" /><h2>无法播放</h2><p>{{ error }}</p>
      <button class="btn" @click="leave">返回</button>
    </section>
    <LoaderCircle v-else-if="!item || buffering" :size="42" class="spin" />
    <div v-else class="play-center controls flex">
      <button aria-label="后退 10 秒" @click="seek(position - 10)"><RotateCcw /><span>10</span></button>
      <button class="toggle" :aria-label="paused ? '播放' : '暂停'" @click="toggle">
        <Play v-if="paused" fill="currentColor" /><Pause v-else fill="currentColor" />
      </button>
      <button aria-label="前进 10 秒" @click="seek(position + 10)"><RotateCw /><span>10</span></button>
    </div>
    <footer v-if="item && !error" class="player-bottom controls" @pointerdown="wake">
      <input type="range" aria-label="播放进度" :value="current" :max="duration || 1" min="0" step="0.05"
        :style="{ '--played': current / (duration || 1) * 100 + '%' }"
        @input="dragging = Number($event.target.value)" @change="seek(Number($event.target.value))" @pointercancel="dragging = null">
      <div class="flex">
        <button class="icon" :aria-label="muted ? '取消静音' : '静音'" @click="player.muted = !player.muted">
          <VolumeX v-if="muted" /><Volume2 v-else />
        </button>
        <span>{{ time(current) }} <span class="muted"> / {{ time(duration) }}</span></span>
        <div class="grow"></div>
        <button class="icon" :aria-label="fullscreen ? '退出全屏' : '全屏'" @click="full">
          <Minimize v-if="fullscreen" /><Maximize v-else />
        </button>
      </div>
    </footer>
  </main>
</template>
