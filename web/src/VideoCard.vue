<script setup>
import { computed, ref } from 'vue'
import { Film, Play, Check, X, Heart } from '@lucide/vue'
import { time, ago, resolution, cover, api, ask, notify } from './state'

const props = defineProps({ item: Object, wide: Boolean, resume: Boolean, history: Boolean })
const emit = defineEmits(['removed'])
const broken = ref(false)
const v = computed(() => props.item)
const play = computed(() => '#play/' + v.value.id)
function forget() {
  ask('移除观看记录', '移除《' + v.value.title + '》的观看记录和续播进度？视频文件会保留。', async () => {
    await api('videos/' + v.value.id + '/progress', 'DELETE')
    emit('removed')
    notify('观看记录已移除')
  })
}
</script>

<template>
  <article class="video-card" :class="{ portrait: !wide && item.kind === 'movie' }">
    <div class="frame">
      <a class="media-link" :href="resume ? play : '#item/' + item.id" :aria-label="item.title">
        <img v-if="item.cover && !broken" :src="cover(item)" alt="" loading="lazy" decoding="async" @error="broken = true">
        <div v-else class="no-cover"><Film :size="38" /></div>
        <span v-if="item.height" class="tag res">{{ resolution(item) }}</span>
        <span v-if="item.duration" class="tag runtime">{{ time(item.duration) }}</span>
        <span v-if="item.ended" class="played"><Check :size="14" :stroke-width="3" /></span>
        <span v-if="item.favorite" class="favorite-mark"><Heart :size="15" fill="currentColor" /></span>
        <div v-if="item.position && !item.ended" class="track">
          <i :style="{ width: (100 * item.position / item.duration) + '%' }" />
        </div>
      </a>
      <span v-if="resume" class="play-now" aria-hidden="true"><Play fill="currentColor" /></span>
      <a v-else class="play-now" :href="play" :aria-label="'播放 ' + item.title"><Play fill="currentColor" /></a>
    </div>
    <div class="flex caption">
      <div class="grow">
        <a :href="'#item/' + item.id" class="truncate" :title="item.title">{{ item.title }}</a>
        <small v-if="resume || history" class="truncate">
          {{ ago(item.updated) }} · {{ item.ended ? '已看完' : '剩余 ' + time(item.duration - item.position) }}
        </small>
        <small v-else-if="item.year || item.genre" class="truncate">{{ [item.year, item.genre].filter(Boolean).join(' · ') }}</small>
      </div>
      <button v-if="history" class="icon" aria-label="移除记录" @click="forget"><X /></button>
    </div>
  </article>
</template>
