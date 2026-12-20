<script setup>
import { ref, watch, onUnmounted } from 'vue'
import { Trash2, Plus, FolderOpen, RefreshCw, Monitor, LogOut, ShieldCheck, ChevronRight, HardDrive, Smartphone, Server } from '@lucide/vue'
import { api, app, ask, notify, sync, kindNames } from './state'
import Connect from './Connect.vue'

const server = ref()
const locationHost = location.host
const encoderName = { libx264: 'CPU · x264', h264_nvenc: 'NVIDIA · NVENC', h264_qsv: 'Intel · Quick Sync', h264_amf: 'AMD · AMF' }
let timer
onUnmounted(() => clearTimeout(timer))
async function load() {
  if (!app.host) return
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
  ask('解除本机配对', '再次进入时，需要在 Windows 主机上生成新的配对码。', async () => {
    await api('logout', 'POST')
    app.authorized = false
    location.replace('#home')
  }, '解除配对')
}
</script>

<template>
  <div class="page-title flex"><h1>设置</h1></div>
  <div class="settings">
    <template v-if="app.host">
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
      <Connect wide />
      <a class="admin-entry panel flex" href="#admin"><Server /><span class="grow"><b>管理后台</b><small>用户、设备、播放状态和系统服务</small></span><ChevronRight /></a>
      <section v-if="server" class="panel">
        <h2 class="flex"><Monitor /> 主机服务</h2>
        <div class="setting-row"><span>版本</span><b>LanPlayer v{{ app.version }}</b></div>
        <div class="setting-row"><span>数据目录</span><b>{{ server.data }}</b></div>
        <div class="setting-row"><span>FFmpeg</span><b>{{ server.ffmpeg ? '可用' : '未找到，无法生成封面' }}</b></div>
        <div class="setting-row"><span>FFprobe</span><b>{{ server.ffprobe ? '可用' : '未找到，视频信息可能缺失' }}</b></div>
        <div class="setting-row"><span>播放模式</span><b>原画优先 · 自动兼容</b></div>
        <div class="setting-row"><span>转码编码器</span><b>{{ server.playback.probing ? '正在试编码…' : encoderName[server.playback.encoder] || '不可用' }}</b></div>
        <div class="setting-row"><span>可用编码器</span><b>{{ server.playback.available.map(n => encoderName[n]).join('、') || '无' }}</b></div>
      </section>
    </template>
    <section v-else class="panel">
      <h2 class="flex"><Smartphone /> 我的设备</h2>
      <div class="setting-row"><span>已连接</span><b>{{ locationHost }}</b></div>
      <div class="setting-row"><span>播放器版本</span><b>v{{ app.version }}</b></div>
      <div class="setting-row"><span>播放模式</span><b>原画优先 · 自动兼容</b></div>
      <p class="muted flex"><ShieldCheck /> 已配对设备共享观看进度，媒体库由主机管理。</p>
      <button class="btn" @click="logout"><LogOut /> 解除本机配对</button>
    </section>
  </div>
</template>
