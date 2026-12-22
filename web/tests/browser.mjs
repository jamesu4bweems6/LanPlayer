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
async function checkPlayerEntry(page, launch) {
  await page.evaluate(() => {
    window.entryEffects = []
    document.addEventListener('animationstart', function record(e) {
      if (['cover-reveal', 'player-enter'].includes(e.animationName)) window.entryEffects.push(e.animationName)
      if (e.animationName === 'player-enter') document.removeEventListener('animationstart', record)
    })
  })
  await launch()
  await page.waitForFunction(() => window.entryEffects.includes('player-enter'))
  if (await page.evaluate(() => !!document.startViewTransition)) {
    assert.ok(await page.evaluate(() => window.entryEffects.includes('cover-reveal')))
  }
  await page.locator('.player-opening-cover').waitFor({ state: 'detached' })
  await page.locator('video').waitFor()
}
async function checkPlayerReturn(page, close, cover) {
  const animated = await page.evaluate(() => {
    if (!document.startViewTransition || matchMedia('(prefers-reduced-motion: reduce)').matches) return false
    window.landing = null
    document.addEventListener('animationstart', function record(e) {
      if (e.animationName !== 'frame-return') return
      document.removeEventListener('animationstart', record)
      window.landing = document.querySelector('.player-return-target').getBoundingClientRect().toJSON()
    })
    return true
  })
  await close()
  await cover.waitFor()
  if (!animated) return
  await page.waitForFunction(() => window.landing)
  const box = await cover.boundingBox()
  const landing = await page.evaluate(() => window.landing)
  for (const [axis, size] of [['x', 'width'], ['y', 'height']]) {
    assert.ok(Math.abs(landing[axis] + landing[size] / 2 - box[axis] - box[size] / 2) < 2, 'incorrect landing ' + axis)
  }
  await page.locator('.player-return-target').waitFor({ state: 'detached' })
}
async function checkScrolledReturn(phone) {
  await phone.setViewportSize({ width: 390, height: 490 })
  await link(phone, '首页').tap()
  const card = phone.locator('.frame').filter({ has: phone.locator('a.play-now[aria-label="播放 纪念日"]') })
  await card.waitFor()
  await card.evaluate(el => el.scrollIntoView({ behavior: 'instant', block: 'center', inline: 'center' }))
  await phone.waitForFunction(() => document.querySelector('a.play-now[aria-label="播放 纪念日"]')
    ?.closest('.frame').querySelector('img')?.naturalWidth &&
    !document.getAnimations().some(a => a.animationName === 'row-in' && a.playState !== 'finished'))
  const offsets = () => card.evaluate(el => [scrollY, el.closest('.rail').scrollLeft])
  const before = await offsets()
  assert.ok(before.every(n => n > 0))
  await checkPlayerEntry(phone, () => card.locator('a.play-now').press('Enter'))
  await phone.waitForFunction(() => document.querySelector('video')?.readyState >= 2)
  await checkPlayerReturn(phone, () => phone.keyboard.press('Escape'), card.locator('img'))
  assert.deepEqual(await offsets(), before)
  await phone.setViewportSize({ width: 390, height: 844 })
  console.log('PASS return to a horizontally and vertically scrolled cover via Escape')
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
  assert.equal((await fetch(url + '/api/admin/status')).status, 401)
  browser = await chromium.launch({ channel: process.env.BROWSER_CHANNEL || 'chrome', headless: true, args: ['--no-proxy-server'] })
  const pc = await browser.newPage({ viewport: { width: 1440, height: 900 } })
  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true,
    userAgent: 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Mobile Safari/537.36' })
  observe(pc)
  observe(phone)
  await pc.goto(url)
  const password = 'test password 123'
  const fillCredentials = async (page, username) => {
    await page.getByLabel('用户名', { exact: true }).fill(username)
    await page.getByLabel('密码', { exact: true }).fill(password)
  }
  await pc.getByRole('heading', { name: '创建管理员账户' }).waitFor()
  await shot(pc, 'setup')
  await fillCredentials(pc, 'owner')
  await btn(pc, '创建管理员并进入').click()
  await btn(pc, '添加媒体库').waitFor()
  const links = await (await pc.request.get(url + '/api/admin/links')).json()
  assert.ok(links.length, 'Test needs a private LAN adapter')
  const status = await (await pc.request.get(url + '/api/admin/status')).json()
  assert.ok(status.ffmpeg && status.ffprobe, 'Both tools should be available')
  if (bundled) console.log('PASS bundled tools without PATH')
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
  await phone.goto(links[0].url)
  await btn(phone, '登录').waitFor()
  await shot(phone, 'login')
  await fillCredentials(phone, 'owner')
  await btn(phone, '登录').tap()
  await link(phone, '设置').tap()
  await phone.locator('.admin-entry').tap()
  await btn(phone, '服务').tap()
  await btn(phone, '保存设置').waitFor()
  const decoder = phone.getByLabel('HEVC 解码器', { exact: true })
  assert.equal(await decoder.inputValue(), 'auto')
  await decoder.selectOption('hevc')
  const savedDecoder = phone.waitForResponse(r => r.url().endsWith('/api/admin/config'))
  await btn(phone, '保存设置').tap()
  assert.equal((await (await savedDecoder).json()).hevcDecoder, 'hevc')
  await shot(phone, 'phone-access-settings')
  await link(phone, '首页').tap()
  await phone.locator('.lib-tile').tap()
  await link(phone, '文件夹').tap()
  await phone.locator('.directories a').filter({ hasText: '旅行' }).tap()
  await phone.locator('.directories a').filter({ hasText: '夏季' }).tap()
  await phone.locator('.media-link[aria-label="海边日记 01"]').tap()
  await link(phone, '播放').waitFor()
  await phone.waitForFunction(() => document.querySelector('.backdrop img')?.naturalWidth > 0)
  await shot(phone, 'detail')
  console.log('PASS mobile login, nested folders and details')
  await checkPlayerEntry(phone, () => link(phone, '播放').tap())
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
  await checkPlayerReturn(phone, () => btn(phone, '返回').tap(), phone.locator('.backdrop img'))
  await phone.getByText(/继续播放 00:/).waitFor()
  await link(phone, '首页').tap()
  await phone.getByText('继续观看', { exact: true }).waitFor()
  await shot(phone, 'phone-home')
  await pc.bringToFront()
  await pc.getByText('继续观看', { exact: true }).waitFor({ timeout: 18000 })
  await pc.waitForFunction(() => document.querySelector('.media-link[href^="#play/"] img')?.naturalWidth > 0)
  await shot(pc, 'home')
  await checkPlayerEntry(pc, () => pc.locator('.media-row').filter({ hasText: '继续观看' }).locator('.media-link').first().click())
  console.log('PASS phone detail and desktop resume cover transitions')
  await pc.waitForFunction(() => {
    const video = document.querySelector('video')
    return video?.currentTime > 11 && video.readyState >= 2
  })
  await checkPlayerReturn(pc, () => pc.goBack(), pc.locator('.media-link[href^="#play/"] img').first())
  console.log('PASS return from player to detail and original resume card via button and browser back')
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
  await checkScrolledReturn(phone)
  await link(pc, '设置').click()
  await pc.locator('.admin-entry').click()
  await btn(pc, '会话').click()
  await btn(pc, '结束会话').click()
  await btn(pc.locator('dialog'), '结束会话').click()
  await pc.locator('dialog').waitFor({ state: 'hidden' })
  await btn(pc, '结束会话').waitFor({ state: 'hidden' })
  await phone.goto(links[0].url)
  await btn(phone, '注册账户').tap()
  await fillCredentials(phone, 'member')
  await btn(phone, '注册并进入').tap()
  await phone.getByText('暂无可访问的媒体库').waitFor()
  await link(phone, '设置').tap()
  await btn(phone, '退出登录').waitFor()
  assert.equal(await phone.locator('.admin-entry').count(), 0)
  await btn(pc, '用户').click()
  const member = pc.locator('.admin-list-row').filter({ hasText: 'member' })
  await btn(member, '编辑').click()
  await pc.getByLabel('家庭录像', { exact: true }).check()
  await btn(pc, '保存用户').click()
  await pc.locator('dialog').waitFor({ state: 'hidden' })
  await phone.reload()
  await link(phone, '首页').tap()
  await phone.locator('.lib-tile').waitFor()
  await link(phone, '设置').tap()
  await btn(phone, '退出登录').tap()
  await btn(phone.locator('dialog'), '退出登录').tap()
  await btn(phone, '登录').waitFor()
  await btn(pc, '服务').click()
  const toggle = pc.getByRole('checkbox', { name: '要求用户登录' })
  assert.ok(await toggle.isChecked())
  const changeLogin = async required => {
    await toggle.setChecked(required)
    const saved = pc.waitForResponse(r => r.url().endsWith('/api/admin/config'))
    await btn(pc, '保存设置').click()
    assert.equal((await saved).status(), 200)
  }
  await changeLogin(false)
  await shot(pc, 'access-settings')
  await phone.reload()
  await phone.locator('.lib-tile').waitFor()
  await btn(phone, '登录').tap()
  await btn(phone, '返回浏览').tap()
  await phone.locator('.lib-tile').waitFor()
  await link(phone, '收藏').tap()
  await btn(phone, '登录账户').tap()
  await fillCredentials(phone, 'member')
  await btn(phone, '登录').tap()
  await phone.getByText('还没有收藏，打开视频详情即可添加').waitFor()
  await link(phone, '设置').tap()
  await btn(phone, '退出登录').tap()
  await btn(phone.locator('dialog'), '退出登录').tap()
  await phone.locator('.lib-tile').waitFor()
  await changeLogin(true)
  await phone.reload()
  await btn(phone, '登录').waitFor()
  await fillCredentials(phone, 'member')
  await btn(phone, '登录').tap()
  await phone.locator('.lib-tile').waitFor()
  const extToggle = pc.getByRole('checkbox', { name: '允许通过外部网址访问' })
  const extInput = pc.getByLabel('外部访问网址', { exact: true })
  assert.ok(!(await extToggle.isChecked()))
  await extToggle.setChecked(true)
  await btn(pc, '保存外部访问').click()
  await pc.getByText('请至少填写一个外部访问网址').waitFor()
  await extInput.fill('https://Video.Example.COM/\nhttp://home.ddns.net:18098')
  const savedExternal = pc.waitForResponse(r => r.url().endsWith('/api/admin/config'))
  await btn(pc, '保存外部访问').click()
  const extConfig = await (await savedExternal).json()
  assert.equal(extConfig.externalEnabled, true)
  assert.deepEqual(extConfig.externalUrls, ['https://video.example.com', 'http://home.ddns.net:18098'])
  await pc.locator('.external-preview img[alt="外部网址访问二维码"]').waitFor()
  assert.equal(await pc.getByLabel('外部访问地址', { exact: true }).locator('option').count(), 2)
  await shot(pc, 'external-settings')
  await link(pc, '设置').click()
  await pc.getByRole('heading', { name: '外部网址访问' }).waitFor()
  await pc.locator('img[alt="外部网址访问二维码"]').waitFor()
  await pc.locator('.admin-entry').click()
  await btn(pc, '服务').click()
  await pc.getByRole('checkbox', { name: '允许通过外部网址访问' }).setChecked(false)
  const disabledExternal = pc.waitForResponse(r => r.url().endsWith('/api/admin/config'))
  await btn(pc, '保存外部访问').click()
  assert.equal((await (await disabledExternal).json()).externalEnabled, false)
  await pc.locator('.external-preview').waitFor({ state: 'hidden' })
  assert.equal(await pc.getByLabel('外部访问网址', { exact: true }).inputValue(), 'https://video.example.com\nhttp://home.ddns.net:18098')
  console.log('PASS admin session revocation, member registration and permissions, logout, optional login and external URL settings')
  await link(pc, '设置').click()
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
