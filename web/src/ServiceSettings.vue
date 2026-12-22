<script setup>
import { ref, watch } from 'vue'
import { Server, HardDrive, Monitor, RefreshCw, Trash2, Check, Globe, Copy } from '@lucide/vue'
import { api, ask, notify, size, app, encoderName, hevcDecoderName } from './state'

const props = defineProps({ overview: Object, status: Object })
const emit = defineEmits(['reload'])
const form = ref({
  port: props.overview.config.port,
  enabled: props.overview.config.enabled,
  encoder: props.overview.config.encoder,
  hevcDecoder: props.overview.config.hevcDecoder,
  parallel: props.overview.config.parallel,
  loginRequired: props.overview.config.loginRequired,
})
const externalEnabled = ref(!!props.overview.config.externalEnabled)
const externalText = ref((props.overview.config.externalUrls || []).join('\n'))
const externalLinks = ref([])
const selectedExternal = ref(0)
const busy = ref(false)
const error = ref('')
const externalBusy = ref(false)
const externalError = ref('')
async function loadExternalLinks(enabled = props.overview.config.externalEnabled) {
  if (!enabled) {
    externalLinks.value = []
    selectedExternal.value = 0
    return
  }
  try {
    const all = await api('admin/links')
    externalLinks.value = all.filter(item => item.kind === 'external')
    if (selectedExternal.value >= externalLinks.value.length) selectedExternal.value = 0
  } catch {
    externalLinks.value = []
  }
}
watch(
  () => `${props.overview.config.externalEnabled}:${(props.overview.config.externalUrls || []).join('\n')}`,
  () => { loadExternalLinks(props.overview.config.externalEnabled) },
  { immediate: true },
)
async function perform(fn) {
  busy.value = true
  error.value = ''
  try { await fn(); emit('reload') }
  catch (e) { error.value = e.message }
  finally { busy.value = false }
}
function changeStartup(e) {
  const enabled = e.target.checked
  e.target.checked = !enabled
  perform(async () => {
    await api('admin/startup', 'PUT', { enabled })
    notify(enabled ? '已启用登录自启' : '已关闭登录自启')
  })
}
function save() {
  perform(async () => {
    const saved = await api('admin/config', 'PUT', {
      port: form.value.port,
      enabled: form.value.enabled,
      encoder: form.value.encoder,
      hevcDecoder: form.value.hevcDecoder,
      parallel: form.value.parallel,
      loginRequired: form.value.loginRequired,
    })
    form.value = {
      port: saved.port,
      enabled: saved.enabled,
      encoder: saved.encoder,
      hevcDecoder: saved.hevcDecoder,
      parallel: saved.parallel,
      loginRequired: saved.loginRequired,
    }
    app.loginRequired = saved.loginRequired
    notify('服务设置已保存')
  })
}
function parseLines(text) {
  return text.split(/\r?\n/).map(s => s.trim()).filter(Boolean)
}
async function commitExternal(enabled, urls) {
  externalBusy.value = true
  externalError.value = ''
  try {
    const saved = await api('admin/config', 'PUT', { externalEnabled: enabled, externalUrls: urls })
    externalEnabled.value = !!saved.externalEnabled
    externalText.value = (saved.externalUrls || []).join('\n')
    emit('reload')
    await loadExternalLinks(saved.externalEnabled)
    notify(saved.externalEnabled ? '外部网址访问已开启' : '外部网址访问已关闭')
  } catch (e) {
    externalError.value = e.message
  } finally {
    externalBusy.value = false
  }
}
function saveExternal() {
  const urls = parseLines(externalText.value)
  const enabled = externalEnabled.value
  const currentSaved = props.overview.config.externalUrls || []
  const onCurrentExternal = props.overview.config.externalEnabled && currentSaved.some(u => u.toLowerCase() === location.origin.toLowerCase())
  const willDisconnect = onCurrentExternal && (!enabled || !urls.some(u => u.replace(/\/+$/, '').toLowerCase() === location.origin.toLowerCase()))
  if (willDisconnect) {
    ask('断开当前外部连接', '你当前正通过外部网址访问管理后台。保存后当前地址将无法继续访问，需在主机或局域网内重新配置。', () => commitExternal(enabled, urls), '继续保存')
    return
  }
  commitExternal(enabled, urls)
}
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
function clear(covers) {
  const action = async () => {
    await api('admin/cache', 'POST', { covers })
    notify(covers ? '已开始重建封面' : '内存缓存已清理')
    emit('reload')
  }
  if (covers) ask('重新生成视频截图', '将逐个重新提取视频截图。手动海报、媒体资料和原视频会保留。', action, '重新生成')
  else perform(action)
}
function restart() {
  ask('重启服务', '当前播放将中断。服务启动后，局域网和外部设备可重新连接。', async () => {
    const result = await api('admin/restart', 'POST')
    notify('服务正在重新启动')
    const currentPort = location.port || (location.protocol === 'https:' ? '443' : '80')
    const portChanged = String(result.port) !== props.overview.port
    const directHTTP = location.protocol === 'http:' && currentPort === props.overview.port
    const next = 'http://' + location.hostname + ':' + result.port + '/#admin?tab=service'
    setTimeout(() => { if (portChanged && directHTTP) location.href = next; else location.reload() }, 2300)
  }, '重启')
}
</script>
<template>
  <div class="admin-stack">
    <form class="panel" @submit.prevent="save">
      <h2 class="flex"><Server /> 服务设置</h2>
      <div v-if="overview.windows" class="setting-row">
        <div><b>登录 Windows 时自动启动</b><small>当前 Windows 用户登录后在后台运行</small></div>
        <input type="checkbox" class="switch" aria-label="登录 Windows 时自动启动" :disabled="busy" :checked="overview.startup" @change="changeStartup">
      </div>
      <div class="setting-row">
        <div><b>要求用户登录</b><small>关闭后，访客可观看所有未设置 PIN 的媒体库。管理后台仍需管理员登录。</small></div>
        <input v-model="form.loginRequired" type="checkbox" class="switch" aria-label="要求用户登录">
      </div>
      <div class="setting-row">
        <div><b>服务端口</b><small>当前端口 {{ overview.port }}，修改后需重启</small></div>
        <input v-model.number="form.port" class="short-input" type="number" min="1" max="65535" required aria-label="服务端口">
      </div>
      <div class="setting-row">
        <div><b>允许转封装和转码</b><small>关闭后仅支持原文件直放</small></div>
        <input v-model="form.enabled" type="checkbox" class="switch" aria-label="允许转封装和转码">
      </div>
      <div class="setting-row">
        <div><b>HEVC 解码器</b><small>{{ overview.playback.probing ? '正在试解码…' : '当前可用 · ' + (hevcDecoderName[overview.playback.hevcDecoder] || '无') }}</small></div>
        <select v-model="form.hevcDecoder" :disabled="!form.enabled || overview.playback.probing" aria-label="HEVC 解码器">
          <option value="auto">自动选择</option>
          <option v-for="dec in overview.playback.hevcDecoders" :key="dec" :value="dec">{{ hevcDecoderName[dec] || dec }}</option>
        </select>
      </div>
      <div class="setting-row">
        <div><b>视频编码器</b><small>{{ overview.playback.probing ? '正在试编码…' : '当前可用 · ' + (encoderName[overview.playback.encoder] || '无') }}</small></div>
        <select v-model="form.encoder" :disabled="!form.enabled" aria-label="视频编码器">
          <option value="auto">自动选择</option>
          <option v-for="enc in overview.playback.available" :key="enc" :value="enc">{{ encoderName[enc] || enc }}</option>
        </select>
      </div>
      <div class="setting-row">
        <div><b>同时处理的分片数</b><small>降低并发数可减少 CPU 和内存开销</small></div>
        <select v-model.number="form.parallel" :disabled="!form.enabled" aria-label="同时处理的分片数">
          <option v-for="n in 6" :key="n" :value="n">{{ n }}</option>
        </select>
      </div>
      <p v-if="error" class="error">{{ error }}</p>
      <div class="admin-actions flex">
        <button class="btn primary" :disabled="busy"><Check /> 保存设置</button>
        <button class="btn" type="button" :disabled="busy" @click="restart"><RefreshCw /> 重启服务</button>
        <small v-if="String(overview.config.port) !== overview.port">重启后端口为 {{ overview.config.port }}</small>
      </div>
    </form>
    <form class="panel" @submit.prevent="saveExternal">
      <h2 class="flex"><Globe /> 外部网址访问</h2>
      <div class="setting-row">
        <div>
          <b>允许通过外部网址访问</b>
          <small>适配反向代理、Cloudflare Tunnel、frp 或端口转发，保存后立即生效，无需重启</small>
        </div>
        <input v-model="externalEnabled" type="checkbox" class="switch" aria-label="允许通过外部网址访问" :disabled="externalBusy">
      </div>
      <div class="external-field">
        <label for="external-urls">外部访问网址</label>
        <textarea id="external-urls" v-model="externalText" rows="3" spellcheck="false" autocomplete="off"
                  :disabled="externalBusy" placeholder="例如 https://video.example.com&#10;支持多个地址，每行一个"></textarea>
        <small>请填写带 http:// 或 https:// 的站点根地址（不含路径）。通过反向代理访问时，建议保留 Host、X-Forwarded-Proto 和 X-Forwarded-For 请求头。</small>
      </div>
      <p v-if="externalEnabled && !overview.config.loginRequired" class="external-note">
        提示：当前未开启「要求用户登录」，访客也可通过外部网址观看未设置 PIN 的媒体库。
      </p>
      <p v-if="externalError" class="error">{{ externalError }}</p>
      <div class="admin-actions flex">
        <button class="btn primary" :disabled="externalBusy"><Check /> 保存外部访问</button>
      </div>
      <div v-if="externalLinks.length" class="external-preview">
        <div class="lan-address flex">
          <img :src="externalLinks[selectedExternal].qr" alt="外部网址访问二维码" width="124" height="124">
          <div class="grow">
            <p>已生效的外部访问地址</p>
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
      </div>
    </form>
    <section class="panel">
      <h2 class="flex"><HardDrive /> 缓存管理</h2>
      <div class="setting-row"><div><b>内存缓存 · {{ overview.cacheEntries }} 项</b><small>预览图、媒体信息和关键帧索引</small></div>
        <button class="btn small" @click="clear(false)"><Trash2 /> 清理缓存</button>
      </div>
      <div class="setting-row"><div><b>视频截图 · {{ size(overview.coverBytes) }}</b><small>海报另占 {{ size(overview.posterBytes) }}</small></div>
        <button class="btn small" :disabled="app.scan.running" @click="clear(true)"><RefreshCw /> 重建截图</button>
      </div>
    </section>
    <section class="panel">
      <h2 class="flex"><Monitor /> 运行环境</h2>
      <div class="setting-row"><span>服务版本</span><b>LanPlayer v{{ app.version }}</b></div>
      <div class="setting-row"><span>系统托盘</span><b>{{ overview.tray ? '运行中' : '未开启' }}</b></div>
      <div class="setting-row"><span>数据目录</span><b>{{ status.data }}</b></div>
      <div class="setting-row"><span>FFmpeg</span><b>{{ status.ffmpeg ? '可用' : '未找到' }}</b></div>
      <div class="setting-row"><span>FFprobe</span><b>{{ status.ffprobe ? '可用' : '未找到' }}</b></div>
    </section>
  </div>
</template>
