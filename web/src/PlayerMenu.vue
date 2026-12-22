<script setup>
import { computed, onMounted, ref, watch, nextTick } from 'vue'
import { Check, X, Minus, Plus, Shuffle, Play, RotateCcw, Captions, CaptionsOff, AudioLines, ListVideo, MonitorPlay, Gauge, FileText, Clock3, Type, Ratio, Scan, Crop, MoveHorizontal, RectangleHorizontal, ZoomIn, Maximize2 } from '@lucide/vue'
import { canTranscode, qualityOptions } from './useStream'

const props = defineProps({
  tab: String, info: Object, caps: Object, actual: String, quality: String, speed: Number,
  selectedAudio: Number, subtitle: Number, offset: Number, subtitleSize: String,
  aspect: String, zoom: Number, videoSize: Object, canNative: Boolean, rotated: Boolean,
  autoplay: Boolean, random: Boolean, list: Array, index: Number,
})
const emit = defineEmits(['close', 'select', 'toggleAutoplay', 'shuffle', 'delay', 'size', 'zoom', 'nativeFull'])
const titles = { quality: '画质', speed: '播放速度', audio: '音轨', subs: '字幕', aspect: '画面比例', list: '播放列表' }
const icons = { quality: MonitorPlay, speed: Gauge, audio: AudioLines, subs: Captions, aspect: Ratio, list: ListVideo }
const sizes = [['small', '小'], ['normal', '标准'], ['large', '大']]
const aspectModes = [
  ['fit', '自适应', '保持原始比例，显示完整画面', Scan],
  ['cover', '裁剪铺满', '等比缩放填满画面，边缘可能被裁切', Crop],
  ['stretch', '拉伸铺满', '拉伸填满整个画面，无黑边', MoveHorizontal],
  ['16:9', '16:9', '宽屏比例', RectangleHorizontal],
  ['4:3', '4:3', '经典比例', RectangleHorizontal],
  ['21:9', '21:9', '超宽银幕比例', RectangleHorizontal],
]
function gcd(a, b) { return b ? gcd(b, a % b) : a }
const aspectNote = computed(() => {
  const w = props.videoSize?.width || 0
  const h = props.videoSize?.height || 0
  if (!w || !h) return '调整画面比例与填充方式'
  const d = gcd(w, h)
  const rw = w / d, rh = h / d
  const ratio = rw <= 32 && rh <= 32 ? `${rw}:${rh}` : `${(w / h).toFixed(2)}:1`
  return `原始画面 · ${w} × ${h} (${ratio})`
})
const languages = { chi: '中文', zho: '中文', zh: '中文', eng: '英语', en: '英语', jpn: '日语', ja: '日语', kor: '韩语', fra: '法语', spa: '西班牙语' }
function name(t, i) {
  const lang = t.language && t.language !== 'und' ? languages[t.language] || t.language : ''
  return [...new Set([t.title, lang].filter(Boolean))].join(' · ') || (props.tab === 'audio' ? '音轨 ' : '字幕 ') + (i + 1)
}
const options = computed(() => {
  if (props.tab === 'quality') {
    const convert = canTranscode(props.info, props.caps)
    return qualityOptions.map(([key, label, sub]) => {
      const transcode = !['auto', 'original'].includes(key)
      if (props.info.video === 'hevc') {
        if (key === 'auto') sub = convert ? '优先直放 HEVC，必要时转为 H.264' : '主机解码不可用，仅尝试直放 HEVC'
        else if (key === 'original') sub = '保留 HEVC 和默认音轨，不转码'
        else sub = '主机转码 · H.264 · ' + sub
      }
      return { key, label, sub, active: key === props.quality, disabled: transcode && !convert }
    })
  }
  if (props.tab === 'aspect') return aspectModes.map(([key, label, sub, icon]) => ({
    key, label, sub, icon, active: key === props.aspect,
  }))
  if (props.tab === 'speed') return [.5, .75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3].map(key => ({
    key, label: key === 1 ? '1× 正常' : key + '×', active: key === props.speed,
  }))
  const audio = props.tab === 'audio'
  const tracks = audio ? props.info.audio : props.info.subtitles
  const items = tracks.map((t, i) => ({
    key: t.id, label: name(t, i), disabled: !t.supported,
    icon: audio ? AudioLines : t.external ? FileText : Captions,
    sub: [audio ? '' : t.external ? '外挂' : '内嵌', t.codec.toUpperCase(), t.default && '默认', !t.supported && '暂不支持'].filter(Boolean).join(' · '),
    active: t.id === (audio ? props.selectedAudio : props.subtitle),
  }))
  if (!audio) items.unshift({ key: null, label: '关闭字幕', icon: CaptionsOff, active: props.subtitle === null })
  return items
})

const dialog = ref()
const listEl = ref()
const travel = ref(0)
let origin = null
function catchSheet(e) {
  if (props.rotated || e.pointerType === 'mouse' || !e.isPrimary || e.target.closest('button')) return
  origin = { y: e.clientY, id: e.pointerId }
  e.currentTarget.setPointerCapture(e.pointerId)
}
function dragSheet(e) {
  if (e.pointerId !== origin?.id) return
  travel.value = Math.max(0, e.clientY - origin.y)
}
function dropSheet(e) {
  if (e.pointerId !== origin?.id) return
  if (travel.value > 64 && e.type === 'pointerup') emit('close')
  origin = null
  travel.value = 0
}
function trapFocus(e) {
  const buttons = dialog.value.querySelectorAll('button:enabled')
  const first = buttons[0]
  const last = buttons[buttons.length - 1]
  if (e.shiftKey && document.activeElement === first) {
    e.preventDefault()
    last.focus()
  } else if (!e.shiftKey && document.activeElement === last) {
    e.preventDefault()
    first.focus()
  }
}
const start = ref(Math.max(0, props.index - 60))
const end = ref(props.index + 61)
function focusCurrent() {
  nextTick(() => {
    const container = listEl.value
    if (!container) return
    const selected = container.querySelector('.selected:enabled')
    const target = selected || container.querySelector('button:enabled') || dialog.value.querySelector('button')
    target.focus({ preventScroll: true })
    if (selected) container.scrollTop = selected.offsetTop - (container.clientHeight - selected.offsetHeight) / 2
  })
}
onMounted(focusCurrent)
watch(() => props.random, () => {
  start.value = Math.max(0, props.index - 60)
  end.value = props.index + 61
  focusCurrent()
})
</script>
<template>
  <div class="menu-scrim" @click.self="emit('close')">
    <section ref="dialog" class="player-menu" role="dialog" aria-modal="true" :aria-label="titles[tab]"
      :class="{ pulling: travel > 0 }" :style="{ '--pull': travel + 'px' }" @keydown.tab="trapFocus">
      <div class="flex menu-heading" @pointerdown="catchSheet" @pointermove="dragSheet" @pointerup="dropSheet" @pointercancel="dropSheet">
        <component :is="icons[tab]" :size="20" />
        <h2 class="grow">{{ titles[tab] }} <small v-if="tab === 'list'">{{ index + 1 }} / {{ list.length }}</small></h2>
        <button class="icon" aria-label="关闭菜单" @click="emit('close')"><X /></button>
      </div>
      <template v-if="tab === 'list'">
        <div class="queue-options flex">
          <button :class="{ selected: random }" :aria-pressed="random" @click="emit('shuffle')"><Shuffle :size="16" /> 随机</button>
          <button :aria-pressed="autoplay" @click="emit('toggleAutoplay')">自动连播 <i :class="{ on: autoplay }" /></button>
        </div>
        <div ref="listEl" class="menu-scroll">
          <button v-if="start" class="menu-choice" @click="start = Math.max(0, start - 120)">显示更早的视频</button>
          <button v-for="(v, i) in list.slice(start, end)" :key="v.id" class="menu-choice"
                  :class="{ selected: i + start === index }" @click="emit('select', i + start)">
            <Play v-if="index === i + start" :size="14" fill="currentColor" /><small v-else>{{ i + start + 1 }}</small>
            <span class="grow truncate">{{ v.title }}</span>
          </button>
          <button v-if="end < list.length" class="menu-choice" @click="end += 120">显示更多视频</button>
        </div>
      </template>
      <template v-else>
        <div v-if="tab === 'quality'" class="menu-note">当前播放 · {{ actual }}</div>
        <div v-else-if="tab === 'aspect'" class="menu-note">{{ aspectNote }}</div>
        <div ref="listEl" class="menu-scroll" :class="{ speeds: tab === 'speed' }">
          <button v-for="opt in options" :key="opt.key" class="menu-choice" :class="{ selected: opt.active }"
                  :disabled="opt.disabled" :aria-pressed="opt.active" @click="emit('select', opt.key)">
            <component v-if="opt.icon" :is="opt.icon" class="track-icon" :size="20" />
            <span class="grow">{{ opt.label }}<small v-if="opt.sub">{{ opt.sub }}</small></span>
            <span v-if="tab !== 'speed' && !opt.disabled" class="track-check" aria-hidden="true">
              <Check v-if="opt.active" :size="14" :stroke-width="3" />
            </span>
          </button>
          <p v-if="tab === 'subs' && !info.subtitles.length" class="menu-note">没有找到字幕。可在视频旁放置同名 SRT、ASS、SSA 或 VTT 文件。</p>
          <p v-if="tab === 'audio' && !info.audio.length" class="menu-note">没有检测到音轨。</p>
        </div>
        <div v-if="tab === 'aspect'" class="subtitle-adjust">
          <div class="delay-control">
            <span class="adjust-label"><ZoomIn :size="17" />画面缩放</span>
            <div class="adjust-buttons">
              <button aria-label="缩小画面" title="缩小 10%" :disabled="zoom <= 0.5" @click="emit('zoom', zoom - .1)"><Minus /></button>
              <output :class="{ adjusted: zoom !== 1 }" aria-live="polite">{{ Math.round(zoom * 100) }}%</output>
              <button aria-label="放大画面" title="放大 10%" :disabled="zoom >= 2" @click="emit('zoom', zoom + .1)"><Plus /></button>
              <button aria-label="重置画面缩放" title="重置为 100%" :disabled="zoom === 1" @click="emit('zoom', 1)"><RotateCcw /></button>
            </div>
          </div>
          <button v-if="canNative" class="menu-choice native-full-btn" @click="emit('nativeFull')">
            <Maximize2 class="track-icon" :size="20" />
            <span class="grow">系统原生全屏<small>支持画中画，画面比例由系统控制</small></span>
          </button>
        </div>
        <div v-if="tab === 'subs' && subtitle !== null" class="subtitle-adjust">
          <div class="caption-size">
            <span class="adjust-label"><Type :size="17" />字幕大小</span>
            <div class="scale-options" role="group" aria-label="字幕大小">
              <button v-for="[value, title] in sizes" :key="value" :aria-pressed="subtitleSize === value"
                @click="emit('size', value)">{{ title }}</button>
            </div>
          </div>
          <div class="delay-control">
            <span class="adjust-label"><Clock3 :size="17" />时间偏移</span>
            <div class="adjust-buttons">
              <button aria-label="字幕提前 0.5 秒" title="提前 0.5 秒" :disabled="offset <= -120" @click="emit('delay', offset - .5)"><Minus /></button>
              <output :class="{ adjusted: offset !== 0 }" aria-live="polite">{{ offset > 0 ? '+' : '' }}{{ offset.toFixed(1) }} 秒</output>
              <button aria-label="字幕延迟 0.5 秒" title="延迟 0.5 秒" :disabled="offset >= 120" @click="emit('delay', offset + .5)"><Plus /></button>
              <button aria-label="重置字幕偏移" title="重置字幕偏移" :disabled="offset === 0" @click="emit('delay', 0)"><RotateCcw /></button>
            </div>
          </div>
        </div>
      </template>
    </section>
  </div>
</template>
