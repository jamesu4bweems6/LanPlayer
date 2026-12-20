import { chromium } from 'playwright-core'
import { spawn, execFileSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, existsSync, copyFileSync, readFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { once } from 'node:events'
import assert from 'node:assert/strict'
import { testPlayback } from './playback.mjs'

const root = fileURLToPath(new URL('../../', import.meta.url))
const exe = resolve(process.env.LANPLAYER_EXE || join(root, 'dist', 'LanPlayer', 'LanPlayer.exe'))
const tmp = join(root, 'artifacts', 'tmp')
mkdirSync(tmp, { recursive: true })
const work = mkdtempSync(join(tmp, 'browser-'))
const media = join(work, '影片')
const nested = join(media, '旅行', '夏季')
mkdirSync(nested, { recursive: true })
const file = join(nested, '海边日记 01.mp4')
const ffmpeg = process.env.FFMPEG || 'ffmpeg'
execFileSync(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=12',
  '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo', '-t', '26', '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '30',
  '-g', '12', '-movflags', '+faststart', '-c:a', 'aac', file], { windowsHide: true })
const original = readFileSync(file)
copyFileSync(file, join(media, '纪念日.mp4'))
// For a bundled build, verify that the server can find both tools with no system PATH.
const bundled = existsSync(join(dirname(exe), 'bin', 'ffmpeg.exe'))
const env = bundled ? Object.fromEntries(Object.entries(process.env).filter(([key]) => key.toLowerCase() !== 'path')) : process.env
const service = spawn(exe, ['-port', '0', '-data', join(work, 'data'), '-no-open', '-no-tray'], { windowsHide: true, env })
let browser
const errors = []
const shot = async (page, name) => {
  await page.screenshot({ path: join(tmp, name + '.png'), animations: 'disabled', fullPage: true })
  assert.equal(await page.evaluate(() => document.body.scrollWidth <= innerWidth), true, name + ' overflows')
}
const btn = (page, name) => page.getByRole('button', { name, exact: true })
const link = (page, name) => page.getByRole('link', { name, exact: true })
function observe(page) {
  page.setDefaultTimeout(12500)
  page.on('pageerror', e => { console.error(e); errors.push(e) })
  page.on('console', msg => { if (msg.type() === 'error') console.error(msg.text()) })
}
try {
  const url = await new Promise((resolve, reject) => {
    let out = ''
    const timer = setTimeout(() => reject(new Error('server did not start: ' + out)), 8000)
    service.on('error', reject)
    service.stderr.on('data', b => console.error(b.toString()))
    service.stdout.on('data', b => {
      out += b.toString()
      const m = /http:\/\/127\.0\.0\.1:\d+/.exec(out)
      if (m) { clearTimeout(timer); resolve(m[0]) }
    })
  })
  const links = (await (await fetch(url + '/api/admin/devices')).json()).links
  assert.ok(links.length, 'Test needs a private LAN adapter')
  const status = await (await fetch(url + '/api/admin/status')).json()
  assert.ok(status.ffmpeg && status.ffprobe, 'Both tools should be available')
  if (bundled) console.log('PASS bundled tools without PATH')
  browser = await chromium.launch({ channel: process.env.BROWSER_CHANNEL || 'chrome', headless: true, args: ['--no-proxy-server'] })
  const pc = await browser.newPage({ viewport: { width: 1440, height: 900 } })
  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Mobile Safari/537.36' })
  observe(pc)
  observe(phone)
  await pc.goto(url)
  await pc.locator('.qr').waitFor()
  await shot(pc, 'welcome')
  await btn(pc, '添加媒体库').click()
  await btn(pc, '浏览').click()
  await pc.locator('.folder-picker button').first().waitFor()
  await btn(pc, '返回').click()
  await pc.getByPlaceholder('例如 D:\\视频').fill(media)
  await pc.getByPlaceholder('例如 家庭录像').fill('家庭录像')
  await shot(pc, 'new-library')
  await btn(pc, '添加并扫描').click()
  await pc.locator('.frame img').first().waitFor()
  await pc.waitForFunction(() => [...document.querySelectorAll('.frame img')].filter(i => i.naturalWidth > 0).length === 2)
  console.log('PASS host folder picker, add and scan, thumbnails')
  await btn(pc, '连接手机').click()
  await btn(pc, '生成配对码').click()
  const code = await pc.locator('.code-line strong').innerText()
  assert.match(code, /^\d{6}$/)
  await shot(pc, 'connect')
  await phone.goto(links[0].url)
  await phone.locator('.pin').waitFor()
  await shot(phone, 'pair')
  await phone.locator('.pin').fill(code)
  await btn(phone, '配对并进入').tap()
  await phone.locator('.lib-tile').tap()
  await link(phone, '文件夹').tap()
  await phone.locator('.directories a').first().tap()
  await phone.locator('.directories a').first().tap()
  await phone.locator('.media-link').first().tap()
  await link(phone, '播放').waitFor()
  await shot(phone, 'detail')
  console.log('PASS mobile pairing, nested folders and details')
  await link(phone, '播放').tap()
  await phone.locator('video').waitFor()
  // Give metadata-driven autoplay a chance to resolve before testing the tap fallback.
  await phone.waitForFunction(() => document.querySelector('video')?.readyState >= 2)
  const playing = await phone.waitForFunction(() => !document.querySelector('video')?.paused, null, { timeout: 1800 })
    .then(() => true, () => false)
  if (!playing) await btn(phone, '播放').tap()
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > .2)
  await btn(phone, '暂停').tap()
  const seek = await phone.locator('input[type=range]').boundingBox()
  await phone.touchscreen.tap(seek.x + .56 * seek.width, seek.y + seek.height / 2)
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > 11)
  await shot(phone, 'player')
  await btn(phone, '返回').tap()
  await phone.getByText(/继续播放 00:/).waitFor()
  await link(phone, '首页').tap()
  await phone.getByText('继续观看', { exact: true }).waitFor()
  await shot(phone, 'phone-home')
  await pc.bringToFront()
  await btn(pc, '关闭').click()
  await pc.getByText('继续观看', { exact: true }).waitFor({ timeout: 18000 })
  await shot(pc, 'home')
  await pc.locator('.media-row').filter({ hasText: '继续观看' }).locator('.media-link').first().click()
  await pc.waitForFunction(() => document.querySelector('video')?.currentTime > 11)
  await btn(pc, '返回').click()
  console.log('PASS direct H.264/AAC playback, seeking and shared resume')
  await link(phone, '搜索').tap()
  await phone.getByPlaceholder('搜索视频或文件夹').fill('海边')
  await phone.locator('.video-card').first().waitFor()
  assert.equal(await phone.locator('.video-card').count(), 1)
  await link(phone, '观看记录').tap()
  await btn(phone, '移除记录').tap()
  await btn(phone, '移除').tap()
  await phone.getByText('还没有观看记录').waitFor()
  await testPlayback({ phone, pc, media, ffmpeg, btn, link, shot, url })
  await link(pc, '设置').click()
  await btn(pc, '解除配对').click()
  await btn(pc, '确认解除').click()
  await btn(pc, '确认解除').waitFor({ state: 'hidden' })
  await phone.reload()
  await phone.locator('.pin').waitFor()
  await btn(pc, '移除媒体库').click()
  await btn(pc, '移除').click()
  await pc.getByText('还没有媒体库', { exact: false }).waitFor()
  assert.ok(existsSync(file))
  assert.deepEqual(readFileSync(file), original)
  assert.equal(errors.length, 0)
  console.log('PASS search, history removal, revoke, library removal, source unchanged')
} catch (e) {
  for (const [i, c] of (browser?.contexts() || []).entries()) {
    const page = c.pages()[0]
    if (page) {
      console.error(page.url(), (await page.locator('body').innerText()).slice(0, 650))
      await page.screenshot({ path: join(tmp, 'error-' + i + '.png') })
    }
  }
  throw e
} finally {
  await browser?.close()
  if (service.exitCode === null && service.pid) {
    const end = once(service, 'exit')
    service.kill()
    await end
  }
}
