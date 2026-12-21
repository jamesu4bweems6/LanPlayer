<script setup>
import { ref, watch } from 'vue'
import { Plus, LibraryBig, Monitor, ChevronRight } from '@lucide/vue'
import { app, api } from './state'
import Landscape from './Landscape.vue'
import LibraryTile from './LibraryTile.vue'
import VideoCard from './VideoCard.vue'
import Row from './Row.vue'

const home = ref()
const error = ref('')
let sequence = 0
async function load() {
  const n = ++sequence
  try {
    const data = await api('home')
    if (n === sequence) { home.value = data; error.value = '' }
  } catch (e) { error.value = e.message }
}
watch(() => app.refresh, load, { immediate: true })
</script>

<template>
  <div v-if="error" class="empty"><p>{{ error }}</p><button class="btn" @click="load">重试</button></div>
  <div v-else-if="!home" class="home-skeleton" aria-label="正在加载">
    <div class="skeleton-line"></div>
    <div class="skeleton-cards"><div v-for="n in 5" :key="n" class="skeleton-card"></div></div>
    <div class="skeleton-line"></div>
    <div class="skeleton-cards"><div v-for="n in 5" :key="n" class="skeleton-card"></div></div>
  </div>
  <template v-else-if="!home.libraries.length">
    <div v-if="app.user.admin" class="welcome">
      <section class="hero">
        <Landscape />
        <div class="hero-content">
          <div class="online"><i></i> 服务运行中</div>
          <h1>欢迎使用 LanPlayer</h1>
          <p>添加电脑上的视频文件夹，在局域网内随时观看。</p>
          <button class="btn primary big" @click="app.modal = 'library'"><Plus /> 添加媒体库</button>
        </div>
      </section>
    </div>
    <div v-else class="empty">
      <Monitor :size="42" /><h2>暂无可访问的媒体库</h2>
      <p v-if="app.authenticated">请联系管理员为「{{ app.user.name }}」分配媒体库。</p>
      <button v-else class="btn" @click="app.modal = 'auth'">登录账户</button>
    </div>
  </template>
  <template v-else>
    <Row title="我的媒体" to="#libraries" shape="tiles">
      <LibraryTile v-for="l in home.libraries" :key="l.id" :library="l" />
      <button v-if="app.user.admin" class="add-tile" @click="app.modal = 'library'"><Plus :size="23" /> 添加媒体库</button>
    </Row>
    <Row v-if="home.continue.length" title="继续观看" to="#history">
      <VideoCard v-for="v in home.continue" :key="v.id" :item="v" wide resume />
    </Row>
    <Row v-if="home.favorites?.length" title="我的收藏" to="#favorites">
      <VideoCard v-for="v in home.favorites" :key="v.id" :item="v" wide />
    </Row>
    <template v-for="lib in home.libraries" :key="lib.id">
      <Row v-if="home.latest[lib.id]?.length" :title="'最近添加 · ' + lib.name" :to="'#lib/' + lib.id" :shape="lib.kind">
        <VideoCard v-for="v in home.latest[lib.id]" :key="v.id" :item="v" />
      </Row>
    </template>
    <div v-if="!home.libraries.some(lib => lib.count || lib.locked) && !app.scan.running" class="empty">
      <LibraryBig :size="42" /><h2>还没有发现视频</h2>
      <a v-if="app.user.admin" href="#settings" class="btn">检查媒体库 <ChevronRight /></a>
    </div>
  </template>
</template>
