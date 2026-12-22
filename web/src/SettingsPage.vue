<script setup>
import { computed, ref, watch, onMounted, onUnmounted } from 'vue'
import { Trash2, Plus, FolderOpen, RefreshCw, Monitor, LogOut, QrCode, ChevronRight, HardDrive, UserRound, Server, LogIn, Globe, Copy } from '@lucide/vue'
import { api, app, ask, notify, sync, session, kindNames, encoderName, hevcDecoderName } from './state'

const server = ref()
const links = ref([])
const selected = ref(0)
const selectedExternal = ref(0)
const lanLinks = computed(() => links.value.filter(l => l.kind !== 'external'))
const externalLinks = computed(() => links.value.filter(l => l.kind === 'external'))
async function copyUrl(url) {
  try {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(url)
    } else {
      const input = document.createElement('textarea')
      input.value = url
      input.style.position = 'fixed'
      input.style.opacity = '0'
      document.body.appendChild(input)
      input.select()
      document.execCommand('copy')
      input.remove()
    }
    notify('已复制访问地址')
  } catch {
    notify('复制失败，请手动复制地址')
  }
}
onMounted(async () => {
  if (!app.user.admin) return
  try { links.value = await api('admin/links') }
  catch (e) { notify(e.message) }
})
let timer
onUnmounted(() => clearTimeout(timer))
async function load() {
  if (!app.user.admin) return
  try {
    server.value = await api('admin/status')
    clearTimeout(timer)
    if (server.value.playback.probing) timer = setTimeout(load, 1500)
  }
  catch (e) { notify(e.message) }
}
watch(() => app.refresh, load, { immediate: true })
async function rescan() {
  try {
    await api('admin/scan', 'POST')
    await sync(true)
    notify('已请求重新扫描')
  } catch (e) { notify(e.message) }
}
function remove(l) {
  ask('移除媒体库', '将移除「' + l.name + '」的索引、封面缓存和观看记录。主机上的源文件会保留。', async () => {
    await api('admin/libraries/' + l.id, 'DELETE')
    await sync(true)
    notify('媒体库已移除')
  })
}
function logout() {
  ask('退出登录', '确定在此浏览器中退出「' + app.user.name + '」吗？', async () => {
    await api('logout', 'POST')
    await session()
    location.replace('#home')
  }, '退出登录')
}
</script>

<template>
  <div class="page-title flex"><h1>设置</h1></div>
  <div class="settings">
    <section class="panel account-panel flex">
      <UserRound />
      <div class="grow">
        <h2>{{ app.authenticated ? app.user.name : '访客' }}</h2>
        <small>{{ app.user.admin ? '管理员' : app.authenticated ? '普通用户' : '登录后可以收藏视频和同步观看进度。' }}</small>
      </div>
      <button v-if="app.authenticated" class="btn" @click="logout"><LogOut /> 退出登录</button>
      <button v-else class="btn primary" @click="app.modal = 'auth'"><LogIn /> 登录账户</button>
    </section>
    <template v-if="app.user.admin">
      <a class="admin-entry panel flex" href="#admin"><Server /><span class="grow"><b>管理后台</b><small>登录要求、外部访问、用户权限、播放状态和服务设置</small></span><ChevronRight /></a>
      <section class="panel">
        <div class="flex panel-heading">
          <h2 class="flex grow"><FolderOpen /> 媒体库管理</h2>
          <button class="btn small" :disabled="app.scan.running" @click="rescan"><RefreshCw :class="{ spin: app.scan.running }" /> 重新扫描</button>
          <button class="btn small primary" @click="app.modal = 'library'"><Plus /> 添加媒体库</button>
        </div>
        <p v-if="server && !server.libraries.length" class="muted">还没有媒体库，添加一个视频文件夹开始扫描。</p>
        <div v-for="l in server?.libraries" :key="l.id" class="library-row flex">
          <HardDrive />
          <div class="grow">
            <a class="flex" :href="'#lib/' + l.id"><strong>{{ l.name }}</strong><ChevronRight :size="16" /></a>
            <p class="muted">{{ l.root }}</p>
            <small>{{ kindNames[l.kind] }} · {{ l.count }} 个视频 · {{ l.scanned ? '上次扫描 ' + new Date(l.scanned).toLocaleString('zh-CN') : '等待扫描' }}</small>
            <p v-if="l.issue" class="error">{{ l.issue }}</p>
          </div>
          <button class="icon" aria-label="移除媒体库" title="移除媒体库" @click="remove(l)"><Trash2 /></button>
        </div>
      </section>
      <section v-if="lanLinks.length" class="panel">
        <h2 class="flex"><QrCode /> 局域网访问</h2>
        <div class="lan-address flex">
          <img :src="lanLinks[selected].qr" alt="局域网访问二维码" width="124" height="124">
          <div class="grow">
            <p>在同一局域网内扫码或打开以下地址</p>
            <select v-if="lanLinks.length > 1" v-model="selected" aria-label="局域网地址">
              <option v-for="(link, i) in lanLinks" :key="link.url" :value="i">{{ link.url }}</option>
            </select>
            <a v-else :href="lanLinks[selected].url">{{ lanLinks[selected].url }}</a>
            <small>{{ app.loginRequired ? '打开后请使用账户登录。' : '访客可以观看未设置 PIN 的媒体库。' }}</small>
          </div>
        </div>
      </section>
      <section v-if="externalLinks.length" class="panel">
        <h2 class="flex"><Globe /> 外部网址访问</h2>
        <div class="lan-address flex">
          <img :src="externalLinks[selectedExternal].qr" alt="外部网址访问二维码" width="124" height="124">
          <div class="grow">
            <p>通过已配置的外部网址扫码或打开以下地址</p>
            <select v-if="externalLinks.length > 1" v-model="selectedExternal" aria-label="外部访问地址">
              <option v-for="(link, i) in externalLinks" :key="link.url" :value="i">{{ link.url }}</option>
            </select>
            <a v-else :href="externalLinks[selectedExternal].url" target="_blank" rel="noopener noreferrer">{{ externalLinks[selectedExternal].url }}</a>
            <div class="copy-row flex">
              <button type="button" class="btn small" @click="copyUrl(externalLinks[selectedExternal].url)"><Copy /> 复制地址</button>
            </div>
            <small>{{ app.loginRequired ? '打开后请使用账户登录。' : '访客可以观看未设置 PIN 的媒体库。' }}</small>
          </div>
        </div>
      </section>
      <section v-if="server" class="panel">
        <h2 class="flex"><Monitor /> 主机服务</h2>
        <div class="setting-row"><span>版本</span><b>LanPlayer v{{ app.version }}</b></div>
        <div class="setting-row"><span>数据目录</span><b>{{ server.data }}</b></div>
        <div class="setting-row"><span>FFmpeg</span><b>{{ server.ffmpeg ? '可用' : '未找到，无法生成封面' }}</b></div>
        <div class="setting-row"><span>FFprobe</span><b>{{ server.ffprobe ? '可用' : '未找到，视频信息可能缺失' }}</b></div>
        <div class="setting-row"><span>播放模式</span><b>原画优先 · 自动兼容</b></div>
        <div class="setting-row"><span>HEVC 解码器</span><b>{{ server.playback.probing ? '正在试解码…' : hevcDecoderName[server.playback.hevcDecoder] || '不可用' }}</b></div>
        <div class="setting-row"><span>转码编码器</span><b>{{ server.playback.probing ? '正在试编码…' : encoderName[server.playback.encoder] || '不可用' }}</b></div>
        <div class="setting-row"><span>可用编码器</span><b>{{ server.playback.available.map(n => encoderName[n]).join('、') || '无' }}</b></div>
      </section>
    </template>
  </div>
</template>
