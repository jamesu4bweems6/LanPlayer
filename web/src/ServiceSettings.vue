<script setup>
import { ref } from 'vue'
import { Server, HardDrive, Monitor, RefreshCw, Trash2, Check } from '@lucide/vue'
import { api, ask, notify, size, app, encoderName, hevcDecoderName } from './state'

const props = defineProps({ overview: Object, status: Object })
const emit = defineEmits(['reload'])
const form = ref({ ...props.overview.config })
const busy = ref(false)
const error = ref('')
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
    form.value = await api('admin/config', 'PUT', form.value)
    app.loginRequired = form.value.loginRequired
    notify('服务设置已保存')
  })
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
  ask('重启服务', '当前播放将中断。服务启动后，局域网设备可使用新地址重新连接。', async () => {
    const result = await api('admin/restart', 'POST')
    notify('服务正在重新启动')
    const next = 'http://' + location.hostname + ':' + result.port + '/#admin?tab=service'
    setTimeout(() => { if (String(result.port) === location.port) location.reload(); else location.href = next }, 2300)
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
