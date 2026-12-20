<script setup>
import { computed, onMounted, ref } from 'vue'
import { ArrowLeft, Play, RotateCcw, FolderOpen, LoaderCircle } from '@lucide/vue'
import { app, route, back, api, time, size, date, cover, resolution } from './state'
import Row from './Row.vue'
import VideoCard from './VideoCard.vue'

const v = ref()
const related = ref([])
const error = ref('')
const lib = computed(() => app.libraries.find(l => l.id === v.value?.library))
const folder = computed(() => '#lib/' + v.value.library + '?folder=' + encodeURIComponent(v.value.folder))
const resume = computed(() => v.value.position >= 1 && !v.value.ended)
onMounted(async () => {
  try {
    const data = await api('videos/' + route.value.id)
    v.value = data.item
    related.value = data.related
  } catch (e) { error.value = e.message }
})
</script>

<template>
  <div class="details">
    <div v-if="v?.cover" class="backdrop"><img :src="cover(v)" alt=""></div>
    <button class="icon back" aria-label="返回" @click="back(v ? 'lib/' + v.library : 'home')"><ArrowLeft /></button>
    <div v-if="error" class="empty">{{ error }}</div>
    <div v-else-if="!v" class="empty"><LoaderCircle class="spin" /></div>
    <template v-else>
      <div class="detail-info">
        <a class="source flex" :href="folder"><FolderOpen :size="18" />{{ lib?.name }}{{ v.folder && ' / ' + v.folder }}</a>
        <h1>{{ v.title }}</h1>
        <div class="meta flex">
          <span v-if="v.height" class="badge">{{ resolution(v) }}</span>
          <span class="badge">{{ v.file.split('.').pop().toUpperCase() }}</span>
          <span v-if="v.duration">{{ time(v.duration) }}</span>
          <span>{{ size(v.size) }}</span>
          <span v-if="v.ended" class="accent">已看完</span>
        </div>
        <div class="play-actions flex">
          <a class="btn big primary" :href="'#play/' + v.id"><Play fill="currentColor" />{{ resume ? '继续播放 ' + time(v.position) : '播放' }}</a>
          <a v-if="resume" class="btn big" :href="'#play/' + v.id + '?start=0'"><RotateCcw /> 从头播放</a>
        </div>
      </div>
      <div class="file-info">
        <h2>视频信息</h2>
        <dl>
          <div><dt>文件名</dt><dd>{{ v.file.split('/').pop() }}</dd></div>
          <div v-if="v.codec"><dt>视频</dt><dd>{{ v.codec.toUpperCase() }} · {{ v.width }} × {{ v.height }}</dd></div>
          <div v-if="v.audio"><dt>音频</dt><dd>{{ v.audio.toUpperCase() }}</dd></div>
          <div><dt>添加时间</dt><dd>{{ date(v.added) }}</dd></div>
        </dl>
      </div>
      <Row v-if="related.length" title="同一文件夹" :to="folder">
        <VideoCard v-for="item in related" :key="item.id" :item="item" wide />
      </Row>
    </template>
  </div>
</template>
