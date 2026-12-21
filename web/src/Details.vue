<script setup>
import { computed, watch, ref } from 'vue'
import { ArrowLeft, Play, RotateCcw, FolderOpen, LoaderCircle, Heart, Pencil, Star } from '@lucide/vue'
import { app, route, back, api, time, size, date, cover, resolution, notify } from './state'
import MetadataEditor from './MetadataEditor.vue'
import Row from './Row.vue'
import VideoCard from './VideoCard.vue'

const v = ref()
const related = ref([])
const error = ref('')
const lib = computed(() => app.libraries.find(l => l.id === v.value?.library))
const folder = computed(() => '#lib/' + v.value.library + '?folder=' + encodeURIComponent(v.value.folder))
const resume = computed(() => v.value.position >= 1 && !v.value.ended)
const editing = ref(false)
const busy = ref(false)
async function load() {
  try {
    const data = await api('videos/' + route.value.id)
    error.value = ''
    v.value = data.item
    related.value = data.related
  } catch (e) { v.value = null; error.value = e.message }
}
watch(() => app.refresh, load, { immediate: true })
async function favorite() {
  if (!app.authenticated) { app.modal = 'auth'; return }
  if (busy.value) return
  busy.value = true
  try {
    const add = !v.value.favorite
    await api('videos/' + v.value.id + '/favorite', add ? 'PUT' : 'DELETE')
    v.value.favorite = add
    notify(add ? '已加入我的收藏' : '已取消收藏')
  } catch (e) { notify(e.message) }
  finally { busy.value = false }
}
</script>

<template>
  <div class="details">
    <div v-if="v?.cover" class="backdrop"><img :src="cover(v)" alt=""></div>
    <button class="icon back" aria-label="返回" @click="back(v ? 'lib/' + v.library : 'home')"><ArrowLeft /></button>
    <div v-if="error" class="empty">{{ error }}</div>
    <div v-else-if="!v" class="empty"><LoaderCircle class="spin" /></div>
    <template v-else>
      <div class="detail-layout" :class="{ featured: v.hasPoster }">
      <img v-if="v.hasPoster" class="detail-poster" :src="cover(v)" alt="影片海报">
      <div class="detail-info">
        <a class="source flex" :href="folder"><FolderOpen :size="18" />{{ lib?.name }}{{ v.folder && ' / ' + v.folder }}</a>
        <h1>{{ v.title }}</h1>
        <div class="meta flex">
          <span v-if="v.year">{{ v.year }}</span>
          <span v-if="v.rating" class="rating flex"><Star fill="currentColor" :size="15" /> {{ v.rating }}</span>
          <span v-if="v.genre">{{ v.genre }}</span>
          <span v-if="v.height" class="badge">{{ resolution(v) }}</span>
          <span class="badge">{{ v.file.split('.').pop().toUpperCase() }}</span>
          <span v-if="v.duration">{{ time(v.duration) }}</span>
          <span>{{ size(v.size) }}</span>
          <span v-if="v.ended" class="accent">已看完</span>
        </div>
        <p v-if="v.plot" class="plot">{{ v.plot }}</p>
        <div class="play-actions flex">
          <a class="btn big primary" :href="'#play/' + v.id"><Play fill="currentColor" />{{ resume ? '继续播放 ' + time(v.position) : '播放' }}</a>
          <a v-if="resume" class="btn big" :href="'#play/' + v.id + '?start=0'"><RotateCcw /> 从头播放</a>
          <button class="btn big" :class="{ accent: v.favorite }" :aria-pressed="v.favorite" :disabled="busy" @click="favorite">
            <Heart :fill="v.favorite ? 'currentColor' : 'none'" /> {{ v.favorite ? '已收藏' : '收藏' }}
          </button>
          <button v-if="app.user.admin" class="icon" title="编辑影片资料" aria-label="编辑影片资料" @click="editing = true"><Pencil /></button>
        </div>
      </div>
      </div>
      <MetadataEditor v-if="editing" :item="v" @saved="editing = false; load()" @close="editing = false" />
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
