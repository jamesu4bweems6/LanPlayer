import { reactive, shallowRef } from 'vue'

export const app = reactive({
  authorized: false, authenticated: false, loginRequired: true, registered: false, localSetup: false,
  host: false, version: '', ready: false, offline: '', user: {},
  libraries: [], scan: {}, historyRevision: 0, refresh: 0, modal: '', message: '', confirm: null,
})

let timer, revision = 0
export function notify(message) {
  app.message = message
  clearTimeout(timer)
  timer = setTimeout(() => { app.message = '' }, 3200)
}

export async function api(path, method = 'GET', data) {
  const started = revision
  const opts = { method, headers: { 'X-LanPlayer': '1' } }
  if (data instanceof Blob) {
    opts.body = data
  } else if (data) {
    opts.body = JSON.stringify(data)
    opts.headers['Content-Type'] = 'application/json'
  }
  if (path.endsWith('/progress') || path === 'idle') opts.keepalive = true
  let response
  try {
    response = await fetch('/api/' + path, opts)
  } catch {
    throw new Error('无法连接主机，请检查网络和 LanPlayer 服务')
  }
  if (response.status === 401 && path !== 'login' && started === revision) {
    revision++
    app.authorized = false
    app.authenticated = false
    app.user = {}
    app.scan = {}
    app.loginRequired = true
    app.modal = ''
    app.confirm = null
    app.libraries = []
  }
  if (response.status === 204) return
  const json = await response.json().catch(() => null)
  if (!response.ok) throw new Error(json?.error || '请求失败，请重试')
  return json
}

export async function session() {
  const started = ++revision
  app.offline = ''
  try {
    const data = await api('session')
    if (started !== revision) return
    Object.assign(app, data)
    if (app.authorized) await sync(true)
    else {
      app.libraries = []
      app.scan = {}
      app.modal = ''
      app.confirm = null
    }
  } catch (e) { if (started === revision) app.offline = e.message }
  finally { app.ready = true }
}

export async function sync(force = false) {
  if (!app.authorized) return
  const started = revision
  const data = await api('libraries')
  if (!app.authorized || started !== revision) return
  app.loginRequired = data.loginRequired
  const switched = app.user.id !== data.user.id
  if (switched) {
    app.modal = ''
    app.confirm = null
  }
  app.authenticated = !!data.user.id
  const changed = force || switched || app.scan.running || data.scan.running || app.scan.revision !== data.scan.revision
    || JSON.stringify(app.libraries) !== JSON.stringify(data.libraries)
    || app.historyRevision !== data.historyRevision
  app.libraries = data.libraries
  app.user = data.user
  app.scan = data.scan
  app.historyRevision = data.historyRevision
  if (changed) app.refresh++
}

export const route = shallowRef(parseRoute())
function parseRoute() {
  const raw = location.hash.slice(1) || 'home'
  const [address, query] = raw.split('?')
  const [page, id] = address.split('/')
  return { page, id: Number(id), query: new URLSearchParams(query), raw }
}
export function updateRoute() {
  app.modal = ''
  app.message = ''
  app.confirm = null
  route.value = parseRoute()
}

export function back(fallback = 'home') {
  if (history.state?.internal) history.back()
  else location.replace('#' + fallback)
}

export function ask(title, description, action, button = '移除') {
  app.confirm = { title, description, action, button }
}

export const time = seconds => {
  const n = Math.max(0, Math.floor(seconds || 0))
  const h = Math.floor(n / 3600)
  const pad = n => String(n).padStart(2, '0')
  return (h ? h + ':' : '') + pad(Math.floor(n / 60) % 60) + ':' + pad(n % 60)
}
export const size = n => {
  let i = 0
  while (n >= 1024 && i < 4) { n /= 1024; i++ }
  return n.toFixed(i ? 1 : 0) + ' ' + ['B', 'KB', 'MB', 'GB', 'TB'][i]
}
export function resolution(v) {
  const h = Math.min(v.width, v.height)
  return h >= 4320 ? '8K' : h >= 2160 ? '4K' : h >= 1440 ? '2K' : h >= 1080 ? '1080P' : h ? h + 'P' : ''
}
export const date = n => new Date(n).toLocaleDateString('zh-CN')
export function ago(n) {
  const mins = Math.max(0, Math.floor((Date.now() - n) / 60000))
  if (mins < 1) return '刚刚'
  if (mins < 60) return mins + ' 分钟前'
  if (mins < 1440) return Math.floor(mins / 60) + ' 小时前'
  return date(n)
}
export const cover = v => '/api/videos/' + v.id + '/cover?v=' + v.cover
export const kindNames = { video: '个人视频', movie: '电影', tv: '电视剧' }
export const encoderName = { libx264: 'CPU · x264', h264_nvenc: 'NVIDIA · NVENC', h264_qsv: 'Intel · Quick Sync', h264_amf: 'AMD · AMF' }
export const hevcDecoderName = { hevc: 'CPU · 软件解码', hevc_cuvid: 'NVIDIA · NVDEC', hevc_qsv: 'Intel · Quick Sync', hevc_amf: 'AMD · AMF' }
