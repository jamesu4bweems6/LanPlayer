<script setup>
import { onMounted, onUnmounted, ref } from 'vue'
import { Users, LibraryBig, Smartphone, Video, Activity, Server, LogOut, Plus, RefreshCw, UserRound, Wifi, HardDrive } from '@lucide/vue'
import { api, app, route, date, size, time, notify, ask, sync } from './state'
import UserEditor from './UserEditor.vue'
import LibraryEditor from './LibraryEditor.vue'
import ServiceSettings from './ServiceSettings.vue'

const overview = ref(null)
const status = ref(null)
const users = ref([])
const devices = ref([])
const editingUser = ref(null)
const editingLibrary = ref(null)
const tab = ref(route.value.query.get('tab') === 'service' ? 'service' : 'overview')
const error = ref('')
let timer
async function load() {
  try {
    const [o, s, u, d] = await Promise.all([api('admin/overview'), api('admin/status'), api('admin/users'), api('admin/sessions')])
    overview.value = o; status.value = s; users.value = u; devices.value = d
    error.value = ''
  } catch (e) { error.value = e.message }
}
async function saveUser() {
  editingUser.value = null
  await load()
  try { await sync(true); notify('用户已保存') }
  catch (e) { notify(e.message) }
}
function removeUser(user) {
  ask('删除用户', '删除「' + user.name + '」会清除该账户的所有登录会话、收藏和观看记录。', async () => {
    await api('admin/users/' + user.id, 'DELETE')
    await load(); notify('用户已删除')
  }, '删除')
}
function revoke(d) {
  ask('结束会话', '「' + d.username + '」将在这台设备上退出登录，正在播放的视频会中断。', async () => {
    await api('admin/sessions/' + d.id, 'DELETE')
    await load()
    notify('已退出该会话')
  }, '结束会话')
}
onUnmounted(() => clearInterval(timer))
onMounted(() => { load(); timer = setInterval(() => !document.hidden && load(), 5000) })
</script>
<template>
  <div class="admin-page">
    <div class="page-title flex"><h1>管理后台</h1><div class="grow"></div><a href="#home" class="btn">返回首页</a></div>
    <nav class="admin-tabs segments">
      <button :class="{ selected: tab === 'overview' }" @click="tab = 'overview'"><Activity /> 概览</button>
      <button :class="{ selected: tab === 'libraries' }" @click="tab = 'libraries'"><LibraryBig /> 媒体库</button>
      <button :class="{ selected: tab === 'users' }" @click="tab = 'users'"><Users /> 用户</button>
      <button :class="{ selected: tab === 'sessions' }" @click="tab = 'sessions'"><Smartphone /> 会话</button>
      <button :class="{ selected: tab === 'service' }" @click="tab = 'service'"><Server /> 服务</button>
    </nav>
    <p v-if="error" class="error">{{ error }}</p>
    <Transition name="tab" mode="out-in">
      <div :key="overview && status ? tab : 'loading'" class="admin-tab-content">
        <template v-if="overview && status">
          <div v-if="tab === 'overview'" class="admin-stack">
            <section class="stat-grid">
              <div class="panel stat"><Video /><b>{{ overview.videoCount }}</b><span>视频</span></div>
              <div class="panel stat"><HardDrive /><b>{{ size(overview.totalBytes) }}</b><span>原始文件</span></div>
              <div class="panel stat"><Users /><b>{{ overview.users }}</b><span>用户</span></div>
              <div class="panel stat"><Smartphone /><b>{{ overview.devices }}</b><span>登录会话</span></div>
            </section>
            <section class="panel">
              <h2 class="flex"><Activity /> 当前播放</h2>
              <div v-if="!devices.some(d => d.presence.title)" class="empty compact">暂无播放中的登录会话</div>
              <div v-for="d in devices.filter(d => d.presence.title)" :key="d.id" class="activity-row flex">
                <Wifi :class="{ accent: d.presence.online }" />
                <div class="grow"><b>{{ d.name }} · {{ d.username }}</b><small>{{ d.presence.paused ? '已暂停' : '播放中' }} · {{ d.presence.title }} · {{ time(d.presence.position) }} / {{ time(d.presence.duration) }}</small></div>
                <span>{{ size(d.presence.rate) }}/s</span>
              </div>
            </section>
            <section class="panel">
              <h2 class="flex"><RefreshCw /> 扫描与转码</h2>
              <div class="setting-row"><span>扫描状态</span><b>{{ status.scan.running ? '正在扫描 ' + status.scan.library : '空闲' }}</b></div>
              <div class="setting-row"><span>转码任务</span><b>{{ overview.jobs.length }} / {{ overview.config.parallel }}</b></div>
              <div v-for="job in overview.jobs" :key="job.video + ':' + job.segment" class="activity-row flex"><Video /><span class="grow">{{ job.user }} · {{ job.quality }} · 第 {{ job.segment + 1 }} 段</span></div>
            </section>
          </div>
          <div v-else-if="tab === 'libraries'" class="admin-stack">
            <section class="panel">
              <div class="panel-heading flex"><h2 class="grow"><LibraryBig /> 媒体库和权限</h2><button class="btn primary small" @click="app.modal = 'library'"><Plus /> 添加媒体库</button></div>
              <div v-for="l in status.libraries" :key="l.id" class="admin-list-row flex">
                <LibraryBig /><div class="grow"><b>{{ l.name }}</b><small>{{ l.root }} · {{ l.count }} 个视频 · {{ l.protected ? '已设置 PIN' : '无 PIN' }}</small></div>
                <button class="btn small" @click="editingLibrary = l">编辑</button>
              </div>
            </section>
          </div>
          <div v-else-if="tab === 'users'" class="admin-stack">
            <section class="panel">
              <div class="panel-heading flex"><h2 class="grow"><Users /> 用户和权限</h2><button class="btn primary small" @click="editingUser = {}"><Plus /> 添加用户</button></div>
              <div v-for="user in users" :key="user.id" class="admin-list-row flex">
                <UserRound /><div class="grow"><b>{{ user.name }}</b><small>{{ user.admin ? '管理员' : !user.hasPassword ? '待设置密码' : user.enabled ? '已启用' : '已停用' }} · {{ user.all ? '全部媒体库' : user.libraries.length + ' 个媒体库' }} · {{ user.transcode ? '允许转码' : '仅原画' }}</small></div>
                <button class="btn small" @click="editingUser = user">编辑</button>
                <button v-if="!user.admin" class="icon" aria-label="删除用户" @click="removeUser(user)">×</button>
              </div>
            </section>
          </div>
          <section v-else-if="tab === 'sessions'" class="panel">
            <h2 class="flex"><Smartphone /> 登录会话</h2>
            <div v-for="d in devices" :key="d.id" class="admin-list-row flex">
              <Wifi :class="{ accent: d.presence.online }" />
              <div class="grow">
                <b>{{ d.username }} · {{ d.name }}</b>
                <small>{{ d.presence.online ? '在线' : '离线' }} · {{ d.presence.ip || '暂无地址' }} · 有效期至 {{ date(d.expires) }}</small>
              </div>
              <span v-if="d.id === app.user.device" class="count">当前会话</span>
              <button v-else class="btn small" @click="revoke(d)"><LogOut /> 结束会话</button>
            </div>
          </section>
          <ServiceSettings v-else-if="tab === 'service'" :overview="overview" :status="status" @reload="load" />
        </template>
        <div v-else class="empty"><RefreshCw class="spin" /></div>
      </div>
    </Transition>
    <UserEditor v-if="editingUser" :user="editingUser" :libraries="status?.libraries || []" @saved="saveUser" @close="editingUser = null" />
    <LibraryEditor v-if="editingLibrary" :library="editingLibrary" @saved="editingLibrary = null; load(); sync(true)" @close="editingLibrary = null" />
  </div>
</template>
