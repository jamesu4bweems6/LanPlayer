<script setup>
import { ref, computed, watch, onUnmounted, onMounted } from 'vue'
import { Search, ChevronRight, Plus, Folder, LayoutGrid, LoaderCircle, FolderOpen, History, X, ArrowLeft, ArrowDownUp, Shuffle, ListVideo } from '@lucide/vue'
import { LockKeyhole, Heart } from '@lucide/vue'
import { app, route, back, api, notify, sync } from './state'
import { launchQueue } from './queue'
import LibraryTile from './LibraryTile.vue'
import VideoCard from './VideoCard.vue'

const { page, query, id } = route.value
const library = computed(() => app.libraries.find(l => l.id === id))
const title = computed(() => ({ search: '搜索', favorites: '我的收藏', history: '观看记录', libraries: '媒体库' }[page] || library.value?.name || '媒体库'))
const pin = ref('')
const unlockError = ref('')
async function unlock(lock = false) {
  unlockError.value = ''
  try {
    await api('libraries/' + id + '/unlock', lock ? 'DELETE' : 'POST', lock ? null : { pin: pin.value })
    pin.value = ''
    await sync(true)
  } catch (e) { unlockError.value = e.message; if (lock) notify(e.message) }
}
const input = ref()
const term = ref(query.get('q') || '')
const folder = query.get('folder')
const sort = ref(query.get('sort') || (folder === null ? 'added' : 'title'))
const filter = ref(query.get('filter') || '')
const crumbs = folder?.split('/').filter(Boolean) || []
const files = ref([])
const dirs = ref([])
const more = ref(false)
const busy = ref(false)
const error = ref('')
let requestId = 0, debounce
const empty = computed(() => {
  if (page === 'search') return term.value.trim() ? '没有找到匹配的视频' : '输入视频名称或文件夹名称'
  if (page === 'history') return '还没有观看记录'
  if (page === 'favorites') return '还没有收藏，打开视频详情即可添加'
  if (filter.value) return '没有符合条件的视频'
  return app.scan.running ? '正在查找视频…' : '此处还没有视频'
})
const folderLink = path => '#lib/' + id + '?folder=' + encodeURIComponent(path) + '&sort=' + sort.value

function parameters() {
  const params = new URLSearchParams()
  if (page === 'lib') {
    params.set('lib', id)
    if (folder !== null) params.set('folder', folder)
  }
  if (page === 'search') params.set('q', term.value.trim())
  params.set('sort', sort.value)
  params.set('filter', ['history', 'favorites'].includes(page) ? page : filter.value)
  return params
}
async function playList(random) {
  try { await launchQueue(parameters(), random) }
  catch (e) { notify(e.message) }
}
async function load(append = false) {
  const current = ++requestId
  if (page === 'libraries' || (page === 'lib' && (!library.value || library.value.locked))) {
    files.value = []
    dirs.value = []
    return
  }
  if (page === 'search' && !term.value.trim()) {
    files.value = []
    busy.value = false
    more.value = false
    return
  }
  const params = parameters()
  if (append) params.set('offset', files.value.length)
  busy.value = true
  error.value = ''
  try {
    const data = await api('videos?' + params.toString())
    if (current !== requestId) return
    if (!append) dirs.value = data.folders
    files.value = append ? files.value.concat(data.items) : data.items
    more.value = data.more
  } catch (e) { if (current === requestId) error.value = e.message }
  finally { if (current === requestId) busy.value = false }
}
function change() {
  const q = new URLSearchParams()
  if (folder !== null) q.set('folder', folder)
  if (page === 'search') q.set('q', term.value.trim())
  q.set('sort', sort.value)
  if (filter.value) q.set('filter', filter.value)
  history.replaceState(history.state, '', '#' + page + (id ? '/' + id : '') + '?' + q)
  clearTimeout(debounce)
  debounce = setTimeout(load, page === 'search' ? 220 : 0)
}
watch([term, sort, filter], change)
watch(() => app.refresh, () => {
  if (files.value.length <= 48 || library.value?.locked || !library.value || page === 'favorites') load()
})
onMounted(() => { input.value?.focus(); load() })
onUnmounted(() => { clearTimeout(debounce); requestId++ })
</script>

<template>
  <div class="page-title flex">
    <button v-if="page === 'lib' || page === 'search'" class="icon back" aria-label="返回" @click="back('libraries')"><ArrowLeft /></button>
    <h1 class="truncate">{{ title }}</h1>
    <span v-if="library && !library.locked" class="count">{{ library.count }}</span>
    <div class="grow"></div>
    <button v-if="library?.protected && !library.locked && !app.user.admin" class="btn small" @click="unlock(true)"><LockKeyhole /> 锁定</button>
    <button v-if="page === 'libraries' && app.user.admin" class="btn primary" @click="app.modal = 'library'"><Plus /> 添加媒体库</button>
  </div>
  <div v-if="!app.authenticated && ['favorites', 'history'].includes(page)" class="empty">
    <Heart v-if="page === 'favorites'" :size="42" /><History v-else :size="42" />
    <p>登录后即可查看{{ title }}。</p>
    <button class="btn primary" @click="app.modal = 'auth'">登录账户</button>
  </div>
  <form v-else-if="library?.locked" class="panel unlock-panel" @submit.prevent="unlock()">
    <LockKeyhole class="accent" :size="34" /><h2>解锁媒体库</h2>
    <p class="muted">本次解锁在当前设备上有效 12 小时。</p>
    <label class="field">访问 PIN<input v-model="pin" type="password" required inputmode="numeric" pattern="[0-9]{4,8}" autocomplete="off" maxlength="8" placeholder="输入 4 至 8 位数字"></label>
    <p v-if="unlockError" class="error">{{ unlockError }}</p>
    <button class="btn primary">解锁</button>
  </form>
  <template v-else-if="page === 'libraries' || (page === 'lib' && !library)">
    <div v-if="app.libraries.length" class="grid">
      <LibraryTile v-for="l in app.libraries" :key="l.id" :library="l" />
    </div>
    <div v-else class="empty"><FolderOpen :size="42" /><p>{{ app.user.admin ? '请添加视频文件夹。' : '暂无可访问的媒体库。' }}</p></div>
  </template>
  <template v-else>
    <div v-if="page === 'search'" class="search-box flex">
      <Search /><input ref="input" v-model="term" type="text" placeholder="搜索视频或文件夹" aria-label="搜索视频或文件夹">
      <button v-if="term" class="icon" aria-label="清空搜索" @click="term = ''; input.focus()"><X /></button>
    </div>
    <div v-if="page === 'lib'" class="toolbar flex">
      <div class="segments">
        <a :class="{ selected: folder === null }" :href="'#lib/' + id"><LayoutGrid /> 全部</a>
        <a :class="{ selected: folder !== null }" :href="'#lib/' + id + '?folder='"><Folder /> 文件夹</a>
      </div>
      <div class="grow"></div>
      <select v-if="folder === null && app.authenticated" v-model="filter" aria-label="观看状态">
        <option value="">全部状态</option><option value="unwatched">未看</option>
        <option value="watching">观看中</option><option value="watched">已看完</option>
      </select>
      <label class="sort-menu flex"><ArrowDownUp :size="16" />
        <select v-model="sort" aria-label="排序">
          <option value="added">最新添加</option><option value="title">名称</option>
          <option value="duration">时长</option><option value="size">大小</option>
        </select>
      </label>
    </div>
    <div v-if="(files.length || dirs.length) && page !== 'history'" class="play-list-bar flex">
      <button class="btn small primary" @click="playList(false)"><ListVideo /> 顺序播放</button>
      <button class="btn small" @click="playList(true)"><Shuffle /> 随机播放</button>
      <small v-if="dirs.length">包含子文件夹</small>
    </div>
    <nav v-if="folder !== null" class="crumbs flex">
      <a :href="folderLink('')">根目录</a>
      <template v-for="(part, i) in crumbs" :key="i"><ChevronRight :size="15" />
        <a :href="folderLink(crumbs.slice(0, i + 1).join('/'))">{{ part }}</a>
      </template>
    </nav>
    <div v-if="dirs.length" class="grid directories">
      <a v-for="d in dirs" :key="d.name" class="flex" :href="folderLink([...crumbs, d.name].join('/'))">
        <Folder :size="24" /><div class="grow"><strong class="truncate">{{ d.name }}</strong><small>{{ d.count }} 个视频</small></div>
        <ChevronRight :size="18" />
      </a>
    </div>
    <div v-if="error" class="empty"><p>{{ error }}</p><button class="btn" @click="load()">重试</button></div>
    <div v-else-if="!files.length && !dirs.length" class="empty">
      <LoaderCircle v-if="busy" class="spin" />
      <template v-else>
        <History v-if="page === 'history'" :size="42" /><Heart v-else-if="page === 'favorites'" :size="42" /><Search v-else-if="page === 'search'" :size="42" /><Folder v-else :size="42" />
        <p>{{ empty }}</p>
      </template>
    </div>
    <div v-else class="grid" :class="{ posters: library?.kind === 'movie' }">
      <VideoCard v-for="v in files" :key="v.id" :item="v" :wide="!library" :history="page === 'history'" @removed="load()" />
    </div>
    <button v-if="more" class="btn more" :disabled="busy" @click="load(true)">{{ busy ? '加载中…' : '加载更多' }}</button>
  </template>
</template>
