<script setup>
import { computed, ref, watch, onBeforeUnmount } from 'vue'
import { time } from './state'

const props = defineProps({
  video: HTMLVideoElement, videoId: Number, enabled: Boolean, duration: Number,
  position: Number, thumbnails: Boolean, dragging: Number, rotated: Boolean,
})
const emit = defineEmits(['drag', 'seek', 'hover', 'wake'])
const hover = ref(null)
const latest = ref(null)
const buffered = ref([])
const target = computed(() => props.dragging ?? hover.value)
const progress = computed(() => props.dragging ?? props.position)
const anchor = ref(0)
const delta = computed(() => Math.round((target.value ?? 0) - anchor.value))
const url = computed(() => latest.value === null ? '' : '/api/videos/' + props.videoId + '/preview?at=' + latest.value)
const loaded = ref('')
const failed = ref('')
// Retain the last decoded frame until the new frame is ready, so rapid
// drags do not alternate between an image and a black rectangle.
const frames = computed(() => [...new Set([loaded.value, url.value].filter(Boolean))])
let pointer = null
let throttle = null

function fraction(at) {
  return Math.max(0, Math.min(1, at / (props.duration || 1)))
}
function percent(at) { return fraction(at) * 100 + '%' }

watch(() => [props.video, props.enabled, props.duration], ([el, enabled, duration], _, cleanup) => {
  buffered.value = []
  if (!enabled || !duration || !el) { cancel(); return }
  function update() {
    const ranges = el.buffered
    const spans = []
    for (let i = 0; i < ranges.length; i++) {
      spans.push({ left: percent(ranges.start(i)), right: percent(duration - ranges.end(i)) })
    }
    buffered.value = spans
  }
  update()
  for (const event of ['progress', 'seeked', 'playing']) el.addEventListener(event, update)
  cleanup(() => {
    for (const event of ['progress', 'seeked', 'playing']) el.removeEventListener(event, update)
  })
}, { immediate: true })

// The label follows the finger continuously. Only the newest requested two-second
// bucket can replace the thumbnail, even if responses arrive out of order.
watch(target, (at, previous) => {
  if (at === null) {
    clearTimeout(throttle)
    throttle = null
    latest.value = null
    loaded.value = failed.value = ''
    return
  }
  if (previous === null) anchor.value = props.position
  if (!props.thumbnails || throttle) return
  throttle = setTimeout(() => {
    throttle = null
    if (target.value !== null) latest.value = Math.floor(target.value / 2) * 2
  }, latest.value === null ? 55 : 180)
})
function frameReady(e) {
  if (e.target.getAttribute('src') !== url.value) return
  if (e.type === 'error') failed.value = url.value
  else { loaded.value = url.value; failed.value = '' }
}
function point(e) {
  const rect = e.currentTarget.getBoundingClientRect()
  const frac = props.rotated
    ? (e.clientY - rect.top) / (rect.height || 1)
    : (e.clientX - rect.left) / (rect.width || 1)
  return props.duration * Math.min(1, Math.max(0, frac))
}
function start(e) {
  if (!props.enabled || !e.isPrimary || e.button !== 0) return
  pointer = e.pointerId
  e.currentTarget.setPointerCapture(pointer)
  e.currentTarget.focus({ preventScroll: true })
  clearHover()
  anchor.value = props.position
  emit('drag', point(e))
  emit('wake')
}
function move(e) {
  if (pointer === e.pointerId) emit('drag', point(e))
  else if (pointer === null && props.enabled && props.dragging === null && e.pointerType === 'mouse') {
    hover.value = point(e)
    emit('hover', true)
  }
}
function finish(e) {
  if (pointer !== e.pointerId) return
  pointer = null
  clearHover()
  emit('seek', point(e))
}
function clearHover() {
  if (hover.value !== null) {
    hover.value = null
    emit('hover', false)
  }
}
function cancel(e) {
  if (e && pointer !== e.pointerId) return
  clearHover()
  pointer = null
  emit('drag', null)
}
function key(e) {
  const steps = { ArrowLeft: -5, ArrowDown: -5, ArrowRight: 5, ArrowUp: 5, PageDown: -30, PageUp: 30 }
  const at = e.key === 'Home' ? 0 : e.key === 'End' ? props.duration : props.position + steps[e.key]
  if (!Number.isFinite(at)) return
  e.preventDefault()
  e.stopPropagation()
  clearHover()
  emit('seek', at)
}
defineExpose({ cancel })
onBeforeUnmount(() => clearTimeout(throttle))
</script>

<template>
  <div class="timeline" :class="{ inspecting: target !== null, dragging: dragging !== null }"
       :style="{ '--at': percent(progress), '--target': percent(target ?? progress) }">
    <div class="seek-rail" aria-hidden="true">
      <i v-for="(span, i) in buffered" :key="i" class="loaded-segment" :style="span" />
      <i class="played-segment" />
      <i v-if="target !== null && dragging === null" class="hover-marker" />
      <i class="seek-knob" />
    </div>
    <input type="range" aria-label="播放进度" min="0" :max="duration || 1" step="0.05" :value="progress"
      :aria-valuetext="time(progress) + ' / ' + time(duration)" :disabled="!enabled || !duration"
      @pointerdown.prevent="start" @pointermove="move" @pointerup="finish" @pointerleave="clearHover"
      @pointercancel="cancel" @lostpointercapture="cancel" @keydown="key"
      @change="emit('seek', Number($event.target.value))">
    <Transition name="seek-tip">
      <div v-if="target !== null" class="preview" :style="{ '--target': percent(target) }" aria-hidden="true">
        <div v-if="thumbnails && (!url || failed !== url)" class="preview-frame">
          <img v-for="frame in frames" :key="frame" :src="frame" alt="" :class="{ ready: loaded === frame, pending: frame !== url }"
               @load="frameReady" @error="frameReady">
        </div>
        <div class="preview-stamp">
          <b>{{ time(target) }}</b>
          <span v-if="dragging !== null && delta">{{ delta > 0 ? '+' : '−' }}{{ time(Math.abs(delta)) }}</span>
        </div>
      </div>
    </Transition>
  </div>
</template>
