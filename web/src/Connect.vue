<script setup>
import { onMounted, onUnmounted, ref, computed } from 'vue'
import { Smartphone, Unlink, QrCode, MonitorSmartphone, RefreshCw, KeyRound, WifiOff, Copy, Check } from '@lucide/vue'
import { api, date, ago, size, time } from './state'

defineProps({ wide: Boolean })
const devices = ref([])
const links = ref([])
const loaded = ref(false)
const index = ref(0)
const address = computed(() => links.value[index.value])
const code = ref('')
const expiry = ref(0)
const remaining = ref(0)
const error = ref('')
const revoke = ref(0)
const copied = ref(false)
const paired = ref(false)
const users = ref([])
const selected = ref(1)
const codeUser = ref(0)
let poll, tick
let generation = 0
async function load() {
  const current = generation
  try {
    const [data, accounts] = await Promise.all([api('admin/devices'), api('admin/users')])
    if (generation !== current) return
    users.value = accounts.filter(user => user.enabled)
    if (!loaded.value && data.user) selected.value = data.user
    if (!users.value.some(u => u.id === selected.value)) selected.value = 1
    codeUser.value = data.user
    if (code.value && !data.code && data.devices.some(d => !devices.value.some(old => old.id === d.id))) paired.value = true
    code.value = data.code
    remaining.value = data.ttl
    expiry.value = Date.now() + data.ttl * 1000
    devices.value = data.devices
    links.value = data.links
    loaded.value = true
  } catch (e) { error.value = e.message }
}
async function generate() {
  error.value = ''
  try {
    const data = await api('admin/code', 'POST', { user: selected.value })
    generation++
    codeUser.value = selected.value
    code.value = data.code
    paired.value = false
    remaining.value = data.ttl
    expiry.value = Date.now() + data.ttl * 1000
  } catch (e) { error.value = e.message }
}
async function remove(id) {
  try {
    await api('admin/devices/' + id, 'DELETE')
    revoke.value = 0
    await load()
  } catch (e) { error.value = e.message }
}
async function copy() {
  try {
    await navigator.clipboard.writeText(address.value.url)
    copied.value = true
    setTimeout(() => { copied.value = false }, 2000)
  } catch { error.value = '请长按或选中地址复制' }
}
onMounted(() => {
  load()
  poll = setInterval(() => { if (!document.hidden) load() }, 4500)
  tick = setInterval(() => {
    remaining.value = Math.max(0, Math.ceil((expiry.value - Date.now()) / 1000))
    if (!remaining.value) code.value = ''
  }, 1000)
})
onUnmounted(() => { clearInterval(poll); clearInterval(tick) })
</script>

<template>
  <div class="connection" :class="{ wide }">
    <section :class="{ panel: wide }">
      <h2 v-if="wide" class="flex"><QrCode /> 连接手机</h2>
      <div v-if="address" class="qr-row">
        <img class="qr" :src="address.qr" alt="手机访问二维码">
        <div class="grow">
          <p>手机连接同一局域网，扫码打开网页</p>
          <div class="address flex">
            <select v-if="links.length > 1" v-model="index" aria-label="主机地址">
              <option v-for="(link, i) in links" :key="link.url" :value="i">{{ link.url }}</option>
            </select>
            <span v-else>{{ address.url }}</span>
            <button class="icon" :aria-label="copied ? '已复制' : '复制地址'" @click="copy">
              <Check v-if="copied" class="accent" /><Copy v-else />
            </button>
          </div>
          <label class="assign-account flex">配对用户
            <select v-model="selected" aria-label="配对用户">
              <option v-for="u in users" :key="u.id" :value="u.id">{{ u.name }}</option>
            </select>
          </label>
          <div v-if="code && codeUser === selected" class="code-line flex">
            <strong>{{ code }}</strong>
            <small>{{ Math.floor(remaining / 60) }}:{{ String(remaining % 60).padStart(2, '0') }} 后失效</small>
            <button class="icon" aria-label="刷新配对码" @click="generate"><RefreshCw /></button>
          </div>
          <button v-else class="btn soft" @click="generate"><KeyRound />{{ paired ? '配对其他设备' : '生成配对码' }}</button>
        </div>
      </div>
      <p v-else-if="loaded" class="muted flex"><WifiOff /> 未检测到可用的局域网地址。请连接家庭网络后重启服务。</p>
      <p v-if="error" class="error">{{ error }}</p>
    </section>
    <section class="devices" :class="{ panel: wide }">
      <h2 class="flex"><MonitorSmartphone /> 已配对设备 <span class="count">{{ devices.length }}</span></h2>
      <div v-if="!devices.length && loaded" class="no-device">
        <MonitorSmartphone v-if="wide" :size="40" />
        <span>暂无已配对设备</span>
      </div>
      <div v-for="d in devices" :key="d.id" class="device-row flex">
        <Smartphone />
        <div class="grow">
          <strong>{{ d.name }}</strong>
          <span class="device-state" :class="{ accent: d.enabled && d.presence.online }">{{ !d.enabled ? '已停用' : d.presence.online ? '在线' : '离线' }}</span>
          <small>{{ d.username }} · {{ d.presence.ip || '暂无连接记录' }}</small>
          <small v-if="d.presence.title" class="now-playing">{{ d.presence.paused ? '已暂停' : '正在播放' }} · {{ d.presence.title }}</small>
          <small v-if="d.presence.title">{{ time(d.presence.position) }} / {{ time(d.presence.duration) }} · {{ d.presence.mode }}</small>
          <small v-if="d.presence.online">{{ size(d.presence.rate) }}/s · 有效期至 {{ date(d.expires) }}</small>
          <small v-else>{{ d.presence.seen ? ago(d.presence.seen) + '活跃 · ' : '' }}有效期至 {{ date(d.expires) }}</small>
        </div>
        <template v-if="revoke === d.id">
          <button class="btn small" @click="revoke = 0">取消</button>
          <button class="btn small danger" @click="remove(d.id)">确认解除</button>
        </template>
        <button v-else class="icon" aria-label="解除配对" title="解除配对" @click="revoke = d.id"><Unlink /></button>
      </div>
    </section>
  </div>
</template>
