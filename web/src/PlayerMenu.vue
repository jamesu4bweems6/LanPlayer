<script setup>
import { computed, onMounted, ref, watch, nextTick } from 'vue'
import { Check, X, Minus, Plus, Shuffle, Play, RotateCcw } from '@lucide/vue'
import { qualityOptions } from './useStream'

const props = defineProps({
  tab: String, info: Object, caps: Object, actual: String, quality: String, speed: Number,
  selectedAudio: Number, subtitle: Number, offset: Number, autoplay: Boolean, random: Boolean, list: Array, index: Number,
})
const emit = defineEmits(['close', 'select', 'toggleAutoplay', 'shuffle', 'delay'])
const titles = { quality: '画质', speed: '播放速度', audio: '音轨', subs: '字幕', list: '播放列表' }
const languages = { chi: '中文', zho: '中文', zh: '中文', eng: '英语', en: '英语', jpn: '日语', ja: '日语', kor: '韩语', fra: '法语', spa: '西班牙语' }
function name(t, i) {
  const lang = t.language && t.language !== 'und' ? languages[t.language] || t.language : ''
  return [...new Set([t.title, lang].filter(Boolean))].join(' · ') || (props.tab === 'audio' ? '音轨 ' : '字幕 ') + (i + 1)
}
const options = computed(() => {
  if (props.tab === 'quality') return qualityOptions.map(([key, label, sub]) => ({
    key, label, sub, active: key === props.quality, disabled: !['auto', 'original'].includes(key) && !(props.caps.encoder || props.caps.probing),
  }))
  if (props.tab === 'speed') return [.5, .75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3].map(key => ({
    key, label: key === 1 ? '1× 正常' : key + '×', active: key === props.speed,
  }))
  const audio = props.tab === 'audio'
  const tracks = audio ? props.info.audio : props.info.subtitles
  const items = tracks.map((t, i) => ({
    key: t.id, label: name(t, i), disabled: !t.supported,
    sub: [audio ? '' : t.external ? '外挂' : '内嵌', t.codec.toUpperCase(), t.default && '默认', !t.supported && '暂不支持'].filter(Boolean).join(' · '),
    active: t.id === (audio ? props.selectedAudio : props.subtitle),
  }))
  if (!audio) items.unshift({ key: null, label: '关闭字幕', active: props.subtitle === null })
  return items
})

const listEl = ref()
const start = ref(Math.max(0, props.index - 60))
const end = ref(props.index + 61)
function focusCurrent() {
  nextTick(() => listEl.value?.querySelector('.selected')?.scrollIntoView({ block: 'center' }))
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
    <section class="player-menu" role="dialog" :aria-label="titles[tab]">
      <div class="flex menu-heading">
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
        <div v-if="tab === 'subs' && subtitle !== null" class="delay-control flex">
          <span class="grow">字幕偏移</span>
          <button class="icon" aria-label="字幕提前 0.5 秒" :disabled="offset <= -120" @click="emit('delay', offset - .5)"><Minus /></button>
          <span>{{ offset > 0 ? '+' : '' }}{{ offset.toFixed(1) }} 秒</span>
          <button class="icon" aria-label="字幕延迟 0.5 秒" :disabled="offset >= 120" @click="emit('delay', offset + .5)"><Plus /></button>
          <button class="icon" aria-label="重置字幕偏移" @click="emit('delay', 0)"><RotateCcw /></button>
        </div>
        <div ref="listEl" class="menu-scroll" :class="{ speeds: tab === 'speed' }">
          <button v-for="opt in options" :key="opt.key" class="menu-choice" :class="{ selected: opt.active }"
                  :disabled="opt.disabled" @click="emit('select', opt.key)">
            <span class="grow">{{ opt.label }}<small v-if="opt.sub">{{ opt.sub }}</small></span>
            <Check v-if="opt.active && tab !== 'speed'" :size="18" />
          </button>
          <p v-if="tab === 'subs' && !info.subtitles.length" class="menu-note">没有找到字幕。可在视频旁放置同名 SRT、ASS、SSA 或 VTT 文件。</p>
          <p v-if="tab === 'audio' && !info.audio.length" class="menu-note">没有检测到音轨。</p>
        </div>
      </template>
    </section>
  </div>
</template>
