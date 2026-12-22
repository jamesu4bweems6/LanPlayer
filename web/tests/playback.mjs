import { execFileSync } from 'node:child_process'
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import assert from 'node:assert/strict'

async function menuReady(page) {
  await page.locator('.menu-scrim:not(.player-sheet-enter-active):not(.player-sheet-leave-active) .player-menu').waitFor()
}

async function checkControls(page) {
  const faults = await page.locator('.player').evaluate(root => {
    const errors = []
    if (root.scrollTop || root.scrollLeft) errors.push('player scrolled')
    const video = root.querySelector('video').getBoundingClientRect()
    if (Math.abs(video.top) > 1 || Math.abs(video.left) > 1) errors.push('video shifted')
    for (const target of root.querySelectorAll('.controls button:not(:disabled), .timeline input')) {
      const b = target.getBoundingClientRect()
      if (b.width < 43.9 || b.height < 43.9 || b.left < -1 || b.right > innerWidth + 1 || b.top < -1 || b.bottom > innerHeight + 1) {
        errors.push([target.getAttribute('aria-label'), b.toJSON()])
      }
    }
    return errors
  })
  assert.deepEqual(faults, [])
}

async function testPlayerControls({ phone, btn, shot }) {
  const video = phone.locator('video')
  const at = await video.evaluate(v => v.currentTime)
  const timeline = phone.getByRole('slider', { name: '播放进度' })
  const rail = await timeline.boundingBox()
  const y = rail.y + rail.height / 2
  const noImage = route => route.fulfill({ status: 200, contentType: 'image/jpeg', body: '' })
  await phone.route('**/preview?at=*', noImage)
  await phone.mouse.move(rail.x + rail.width / 2, y)
  await phone.locator('.preview-stamp').waitFor()
  await phone.locator('.preview-frame').waitFor({ state: 'detached' })
  assert.match(await phone.locator('.preview-stamp b').innerText(), /00:09/)
  await phone.unroute('**/preview?at=*', noImage)
  await phone.mouse.move(10, 100)
  await phone.locator('.preview').waitFor({ state: 'detached' })
  // An OS gesture can take over a touch at any point. The media must not seek.
  const touch = await phone.context().newCDPSession(phone)
  const finger = (type, x, y) => touch.send('Input.dispatchTouchEvent', {
    type, touchPoints: x == null ? [] : [{ x, y }],
  })
  await finger('touchStart', rail.x + 8, y)
  await finger('touchMove', rail.x + rail.width * .75, y)
  await phone.locator('.timeline.dragging .preview-stamp').waitFor()
  await finger('touchCancel')
  await phone.locator('.preview').waitFor({ state: 'detached' })
  assert.equal(await video.evaluate(v => v.currentTime), at)
  await phone.mouse.move(rail.x + 1, y)
  await phone.mouse.down()
  for (const fraction of [.01, .99]) {
    await phone.mouse.move(rail.x + rail.width * fraction, y)
    await phone.waitForFunction(f => {
      const img = document.querySelector('.preview img.ready:not(.pending)')
      const expected = Math.floor(document.querySelector('video').duration * f / 2) * 2
      return img?.naturalWidth && img.src.endsWith('at=' + expected)
    }, fraction)
    const tip = await phone.locator('.preview').boundingBox()
    assert.ok(tip.x >= 0 && tip.x + tip.width <= phone.viewportSize().width)
    assert.equal(await video.evaluate(v => v.currentTime), at)
  }
  await shot(phone, 'seek-edge')
  await phone.mouse.move(rail.x + rail.width * .4, y)
  await phone.mouse.up()
  await phone.waitForFunction(() => {
    const v = document.querySelector('video')
    return !v.seeking && Math.abs(v.currentTime - v.duration * .4) < .1
  })
  await phone.mouse.move(10, 100)
  await timeline.press('ArrowLeft')
  await phone.waitForFunction(() => {
    const v = document.querySelector('video')
    return !v.seeking && Math.abs(v.currentTime - (v.duration * .4 - 5)) < .1
  })
  await btn(phone, '静音').tap()
  assert.equal(await video.evaluate(v => v.muted), true)
  await btn(phone, '取消静音').tap()
  const painted = () => video.evaluate(v => {
    const stage = v.parentElement
    const w = stage.clientWidth, h = stage.clientHeight
    const r = v.videoWidth / v.videoHeight, s = w / h
    const pw = r > s ? w : h * r, ph = r > s ? w / r : h
    const m = new DOMMatrix(getComputedStyle(v).transform)
    return { w, h, sx: m.a, sy: m.d, width: pw * m.a, height: ph * m.d }
  })
  await btn(phone, '画面比例').tap()
  await menuReady(phone)
  assert.match(await phone.locator('.menu-note').innerText(), /原始画面/)
  await phone.locator('.menu-choice').filter({ hasText: '拉伸铺满' }).tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  const stretched = await painted()
  assert.ok(stretched.width >= stretched.w && stretched.height >= stretched.h &&
    Math.abs(stretched.width - stretched.w) <= 3 && Math.abs(stretched.height - stretched.h) <= 3, JSON.stringify(stretched))
  await btn(phone, '画面比例').tap()
  await menuReady(phone)
  await phone.locator('.menu-choice').filter({ hasText: '4:3' }).tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  const box43 = await painted()
  assert.ok(Math.abs(box43.width / box43.height - 4 / 3) < 0.02, 'expected 4:3 frame: ' + JSON.stringify(box43))
  await btn(phone, '画面比例').tap()
  await menuReady(phone)
  await btn(phone, '放大画面').tap()
  await btn(phone, '放大画面').tap()
  assert.equal(await phone.locator('.subtitle-adjust output').innerText(), '120%')
  const zoomed = await painted()
  assert.ok(Math.abs(zoomed.width / zoomed.height - 4 / 3) < 0.02 && zoomed.sx > 1.19, JSON.stringify(zoomed))
  await btn(phone, '重置画面缩放').tap()
  assert.equal(await phone.locator('.subtitle-adjust output').innerText(), '100%')
  await phone.locator('.menu-choice').filter({ hasText: '自适应' }).tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  const fit = await painted()
  assert.ok(Math.abs(fit.sx - 1) < 0.01 && Math.abs(fit.sy - 1) < 0.01, JSON.stringify(fit))
  await btn(phone, '全屏').tap()
  await phone.waitForFunction(() => document.fullscreenElement === document.querySelector('.player'))
  await btn(phone, '画面比例').tap()
  await menuReady(phone)
  await shot(phone, 'aspect-menu')
  await phone.locator('.menu-choice').filter({ hasText: '裁剪铺满' }).tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  const covered = await painted()
  assert.ok(Math.abs(covered.sx - covered.sy) < 0.01 && covered.width >= covered.w && covered.height >= covered.h, JSON.stringify(covered))
  await shot(phone, 'fullscreen-fill')
  await btn(phone, '字幕').tap()
  await menuReady(phone)
  await btn(phone, '大').tap()
  assert.equal(await btn(phone, '大').getAttribute('aria-pressed'), 'true')
  await btn(phone, '关闭菜单').tap()
  await phone.locator('.live-caption.caption-large').waitFor()
  await btn(phone, '退出全屏').tap()
  await phone.waitForFunction(() => !document.fullscreenElement)
  const keptCover = await painted()
  assert.ok(keptCover.width >= keptCover.w && keptCover.height >= keptCover.h, JSON.stringify(keptCover))
  // Simulate iPhone Safari where Element.requestFullscreen is unavailable:
  // tapping 全屏 must enter rotated CSS web fullscreen with zero black bars instead of webkitEnterFullscreen.
  await phone.evaluate(() => {
    window._nativeFullCalls = 0
    Object.defineProperty(document, 'fullscreenEnabled', { configurable: true, get: () => false })
    Object.defineProperty(document, 'webkitFullscreenEnabled', { configurable: true, get: () => false })
    document.querySelector('video').webkitEnterFullscreen = () => { window._nativeFullCalls++ }
  })
  await btn(phone, '全屏').tap()
  await phone.locator('.player.fullscreen.web-fullscreen.rotated').waitFor()
  assert.equal(await phone.evaluate(() => window._nativeFullCalls), 0)
  await phone.waitForFunction(() => {
    const s = document.querySelector('.player-stage')
    return s && s.clientWidth > s.clientHeight
  })
  const iosCover = await painted()
  assert.ok(iosCover.w > iosCover.h && Math.abs(iosCover.sx - iosCover.sy) < 0.01 &&
    iosCover.width >= iosCover.w && iosCover.height >= iosCover.h, JSON.stringify(iosCover))
  await shot(phone, 'ios-fullscreen-cover')
  await btn(phone, '画面比例').tap()
  await menuReady(phone)
  await phone.getByText('系统原生全屏').waitFor()
  await phone.locator('.menu-choice').filter({ hasText: '拉伸铺满' }).tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  const iosStretch = await painted()
  assert.ok(iosStretch.width >= iosStretch.w && iosStretch.height >= iosStretch.h &&
    Math.abs(iosStretch.width - iosStretch.w) <= 3 && Math.abs(iosStretch.height - iosStretch.h) <= 3, JSON.stringify(iosStretch))
  await btn(phone, '切换竖屏').tap()
  await phone.locator('.player.fullscreen.web-fullscreen:not(.rotated)').waitFor()
  await btn(phone, '退出全屏').tap()
  await phone.locator('.player:not(.fullscreen)').waitFor()
  await phone.evaluate(() => {
    delete document.fullscreenEnabled
    delete document.webkitFullscreenEnabled
    delete document.querySelector('video').webkitEnterFullscreen
  })
  await btn(phone, '画面比例').tap()
  await menuReady(phone)
  await phone.locator('.menu-choice').filter({ hasText: '自适应' }).tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  const restored = await painted()
  assert.ok(Math.abs(restored.sx - 1) < 0.01 && Math.abs(restored.sy - 1) < 0.01, JSON.stringify(restored))
  assert.equal(await video.evaluate(v => v.paused), true)
  // Exercise the WebKit event handlers independently of the standard Fullscreen API.
  await video.dispatchEvent('webkitbeginfullscreen')
  assert.equal(await video.evaluate(v => v.querySelector('track').track.mode), 'showing')
  await video.dispatchEvent('webkitendfullscreen')
  assert.equal(await video.evaluate(v => v.querySelector('track').track.mode), 'hidden')
  await btn(phone, '字幕').tap()
  await menuReady(phone)
  const heading = await phone.locator('.menu-heading').boundingBox()
  await finger('touchStart', 130, heading.y + 20)
  await finger('touchMove', 130, heading.y + 105)
  await finger('touchEnd')
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  await touch.detach()
  await checkControls(phone)
  console.log('PASS preview fallback and edges, touch cancel, keyboard seek, mute, fullscreen fit, captions and sheet gestures')
}

async function testHEVC({ phone, btn, link, shot, audioOnly }) {
  // The desktop browser has no rotation sensor. Keep real fullscreen and real HLS playback.
  await phone.evaluate(() => {
    window.directions = []
    screen.orientation.lock = async direction => { window.directions.push(direction) }
    screen.orientation.unlock = () => { window.directions.push('unlock') }
    const canPlay = HTMLMediaElement.prototype.canPlayType
    window.hevcTypes = []
    HTMLMediaElement.prototype.canPlayType = function (type) {
      if (!/hvc1|hev1/.test(type)) return canPlay.call(this, type)
      window.hevcTypes.push(type)
      return type.includes('hev1') ? 'probably' : ''
    }
  })
  let direct = 0
  // Emulate a device that advertises HEVC support but only presents the audio track.
  await phone.route('**/api/videos/*/stream', route => {
    direct++
    return route.fulfill({ path: audioOnly, contentType: 'video/mp4' })
  })
  const directions = () => phone.evaluate(() => window.directions)
  const pauseAtFrame = async width => {
    await phone.waitForFunction(w => {
      const v = document.querySelector('video')
      return v?.videoWidth === w && v.currentTime > .2 && !v.paused
    }, width)
    await btn(phone, '暂停').tap()
    assert.match(await phone.locator('.player-top .badge').textContent(), /主机解码 · 720P/)
  }
  await phone.getByPlaceholder('搜索视频或文件夹').fill('HEVC')
  await phone.locator('.media-link[aria-label="HEVC 01"]').tap()
  await link(phone, '播放').tap()
  await pauseAtFrame(180)
  assert.equal(direct, 0)
  assert.match(await phone.evaluate(() => window.hevcTypes[0]), /hvc1\.2\.4\.L/)
  await btn(phone, '画质').tap()
  await menuReady(phone)
  await phone.getByText('优先直放 HEVC，必要时转为 H.264').waitFor()
  await shot(phone, 'hevc-quality')
  await btn(phone, '关闭菜单').tap()
  await btn(phone, '全屏').tap()
  await btn(phone, '解锁屏幕方向').waitFor()
  assert.deepEqual(await directions(), ['portrait'])
  await checkControls(phone)
  await shot(phone, 'fullscreen-portrait')
  await btn(phone, '下一个').tap()
  await pauseAtFrame(320)
  assert.ok(direct > 0)
  assert.match(await phone.evaluate(() => window.hevcTypes[1]), /hev1\.1\.6\.L/)
  assert.deepEqual(await directions(), ['portrait', 'landscape'])
  await btn(phone, '解锁屏幕方向').tap()
  await phone.locator('video').dispatchEvent('resize')
  await btn(phone, '锁定屏幕方向').tap()
  await btn(phone, '解锁屏幕方向').waitFor()
  assert.deepEqual(await directions(), ['portrait', 'landscape', 'unlock', 'portrait'])
  await phone.evaluate(() => document.exitFullscreen())
  await btn(phone, '全屏').waitFor()
  assert.equal((await directions()).at(-1), 'unlock')

  await phone.evaluate(() => {
    screen.orientation.lock = () => new Promise(resolve => { window.finishLock = resolve })
  })
  await btn(phone, '全屏').tap()
  await phone.waitForFunction(() => !!window.finishLock)
  await btn(phone, '退出全屏').tap()
  await btn(phone, '全屏').waitFor()
  await phone.evaluate(() => { window.finishLock() })
  assert.equal((await directions()).at(-1), 'unlock')
  await phone.evaluate(() => {
    screen.orientation.lock = async () => { throw new DOMException('Unavailable', 'NotSupportedError') }
  })
  await btn(phone, '全屏').tap()
  await btn(phone, '退出全屏').waitFor()
  assert.equal(await btn(phone, '解锁屏幕方向').count(), 0)
  await btn(phone, '退出全屏').tap()
  await btn(phone, '全屏').waitFor()
  const hev1 = phone.url()
  await btn(phone, '返回').tap()
  console.log('PASS HEVC Main 10, audio-only fallback, portrait/landscape, manual lock, late and rejected lock')

  // Exercise iOS routing and the failure path, not an iPhone hardware decoder.
  // Both original URLs deliberately return audio only, even though the host
  // advertises a working H.264 encoder.
  await phone.locator('video').waitFor({ state: 'detached' })
  await phone.evaluate(() => Object.defineProperty(navigator, 'userAgent', {
    configurable: true, value: 'Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 CriOS/150.0 Mobile/15E148 Safari/604.1',
  }))
  const attempts = []
  const record = r => {
    const path = new URL(r.url()).pathname
    if (/\/(hvc1\.mp4|stream|hls\/.*)$/.test(path)) attempts.push(path.split('/').pop())
  }
  phone.on('request', record)
  await phone.route('**/api/videos/*/hvc1.mp4', route => route.fulfill({ path: audioOnly, contentType: 'video/mp4' }))
  await phone.goto(hev1)
  await phone.getByText(/未进行转码/).waitFor()
  assert.deepEqual([...new Set(attempts)], ['hvc1.mp4', 'stream'])
  await btn(phone, '切换画质').tap()
  await menuReady(phone)
  assert.match(await phone.locator('.menu-choice.selected').innerText(), /原画/)
  await btn(phone, '关闭菜单').tap()
  phone.off('request', record)
  await phone.unroute('**/api/videos/*/hvc1.mp4')
  await phone.unroute('**/api/videos/*/stream')
  await phone.evaluate(() => { delete navigator.userAgent })
  await btn(phone.locator('.player-top'), '返回').tap()
  console.log('PASS simulated iOS Chrome prefers hvc1 and never requests HLS on original playback failure')
}

export async function testPlayback({ phone, pc, media, ffmpeg, btn, link, shot, url }) {
  const dir = join(media, '连播')
  mkdirSync(dir)
  const text = join(dir, '曲目 01.srt')
  writeFileSync(text, '1\n00:00:00,100 --> 00:00:08,500\n字幕验证\n\n2\n00:00:09,000 --> 00:00:17,500\n第二行\n\n')
  const make = (...args) => execFileSync(ffmpeg, ['-v', 'error', ...args], { windowsHide: true })
  make('-f', 'lavfi', '-i', 'testsrc2=size=960x540:rate=24', '-f', 'lavfi', '-i', 'sine=frequency=400',
    '-f', 'lavfi', '-i', 'sine=frequency=550', '-i', text, '-t', '18', '-map', '0:v', '-map', '1:a', '-map', '2:a', '-map', '3:s',
    '-c:v', 'libx264', '-g', '96', '-sc_threshold', '0', '-preset', 'veryfast', '-c:a:0', 'aac', '-c:a:1', 'ac3',
    '-metadata:s:a:0', 'language=eng', '-metadata:s:a:1', 'language=zho', '-metadata:s:s:0', 'language=zho', '-c:s', 'srt', join(dir, '曲目 01.mkv'))
  make('-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=15', '-t', '13', '-c:v', 'mpeg4', join(dir, '曲目 02.avi'))
  const hevc = join(media, '解码')
  mkdirSync(hevc)
  for (const [name, size, pixel, tag] of [['01', '180x320', 'yuv420p10le', 'hvc1'], ['02', '320x180', 'yuv420p', 'hev1']]) {
    make('-f', 'lavfi', '-i', 'testsrc2=size=' + size + ':rate=12', '-f', 'lavfi', '-i', 'sine=frequency=440',
      '-t', '10', '-c:v', 'libx265', '-preset', 'ultrafast', '-x265-params', 'pools=1:log-level=error',
      '-pix_fmt', pixel, '-tag:v', tag, '-c:a', 'aac', join(hevc, 'HEVC ' + name + '.mp4'))
  }
  const audioOnly = join(hevc, 'audio.m4a')
  make('-i', join(hevc, 'HEVC 02.mp4'), '-vn', '-c:a', 'copy', '-movflags', '+faststart', audioOnly)
  const post = await pc.request.post(url + '/api/admin/scan', { headers: { 'X-LanPlayer': '1' } })
  assert.equal(post.status(), 204)
  await pc.waitForFunction(async () => {
    const data = await (await fetch('/api/libraries')).json()
    return !data.scan.running && data.libraries[0].count === 6
  })
  const requests = []
  phone.on('request', r => { if (r.url().includes('/hls/')) requests.push(r.url()) })
  await phone.bringToFront()
  await link(phone, '搜索').tap()
  await phone.getByPlaceholder('搜索视频或文件夹').fill('曲目')
  await btn(phone, '随机播放').waitFor()
  await btn(phone, '顺序播放').tap()
  await phone.locator('video').waitFor()
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > 0.2)
  if ((await phone.locator('.player-top h2').innerText()).includes('02')) {
    assert.match(await phone.locator('.player-top .badge').innerText(), /720P/)
    await btn(phone, '播放列表').tap()
    await phone.locator('.menu-choice').filter({ hasText: '曲目 01' }).tap()
    await phone.waitForFunction(() => document.querySelector('video')?.currentTime > 0.2)
  }
  await btn(phone, '暂停').tap()
  assert.match(await phone.locator('.player-top .badge').innerText(), /转封装/)
  const choose = async (name, key) => {
    await btn(phone, name).tap()
    await phone.locator('.menu-choice').filter({ hasText: key }).first().tap()
  }
  const ready = async () => phone.waitForFunction(() => {
    const v = document.querySelector('video')
    return v && v.readyState >= 2 && !v.seeking && !document.querySelector('.player .spin')
  })
  await choose('播放速度', '1.5×')
  assert.equal(await phone.locator('video').evaluate(v => v.playbackRate), 1.5)
  await choose('字幕', '同名字幕')
  await phone.waitForFunction(() => document.querySelector('video').textTracks[0]?.cues?.length === 2)
  await btn(phone, '字幕').tap()
  await btn(phone, '字幕延迟 0.5 秒').tap()
  await phone.waitForFunction(() => document.querySelector('track')?.track?.cues?.[0]?.startTime > .55)
  await menuReady(phone)
  await shot(phone, 'subtitles')
  await btn(phone, '重置字幕偏移').tap()
  await phone.waitForFunction(() => document.querySelector('track')?.track?.cues?.[0]?.startTime < .2)
  await phone.locator('.menu-choice').filter({ hasText: '内嵌' }).tap()
  await phone.waitForFunction(() => document.querySelector('track')?.track?.cues?.length === 2)
  await choose('音轨', 'AC3')
  await phone.waitForFunction(() => document.querySelector('video')?.readyState >= 2)
  await ready()
  assert.ok(requests.some(u => u.includes('audio=2') && u.includes('.ts?')))
  assert.equal(await phone.locator('video').evaluate(v => v.paused), true)
  await btn(phone, '播放').tap()
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > 1.1)
  await btn(phone, '暂停').tap()
  await btn(phone, '画质').tap()
  await menuReady(phone)
  await shot(phone, 'quality')
  await phone.locator('.menu-choice').filter({ hasText: '360P' }).tap()
  await phone.waitForFunction(() => document.querySelector('video')?.videoHeight === 360)
  await ready()
  const state = await phone.locator('video').evaluate(v => ({ paused: v.paused, at: v.currentTime, rate: v.playbackRate }))
  assert.ok(state.paused && state.at > 1 && state.rate === 1.5, JSON.stringify(state))
  await phone.locator('.live-caption').getByText('字幕验证').waitFor()
  await shot(phone, 'transcoded')
  console.log('PASS HLS remux, audio switching, subtitle tracks and delay, resolution and rate')
  const box = await phone.locator('input[type=range]').boundingBox()
  await phone.mouse.move(box.x + box.width * .68, box.y + 16)
  await phone.waitForFunction(() => document.querySelector('.preview img')?.naturalWidth > 0)
  await shot(phone, 'preview')
  await phone.mouse.move(10, 125)
  await testPlayerControls({ phone, btn, shot })
  await phone.touchscreen.tap(340, 310)
  await phone.touchscreen.tap(340, 310)
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > 10)
  await ready()
  await phone.touchscreen.tap(55, 310)
  await phone.touchscreen.tap(55, 310)
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime < 5)
  await ready()
  await phone.mouse.move(60, 310)
  await phone.mouse.down()
  await phone.mouse.move(240, 310, { steps: 6 })
  await phone.mouse.up()
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > 7)
  await ready()
  await btn(phone, '播放').tap()
  await phone.mouse.move(50, 305)
  await phone.mouse.down()
  await phone.waitForFunction(() => document.querySelector('video')?.playbackRate === 2)
  await phone.mouse.up()
  assert.equal(await phone.locator('video').evaluate(v => v.playbackRate), 1.5)
  await btn(phone, '暂停').tap()
  await btn(phone, '播放列表').tap()
  assert.equal(await phone.locator('.menu-choice').count(), 2)
  await phone.getByRole('button', { name: '随机', exact: true }).tap()
  await menuReady(phone)
  await shot(phone, 'playlist')
  await btn(phone, '关闭菜单').tap()
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  await phone.setViewportSize({ width: 844, height: 390 })
  await checkControls(phone)
  await shot(phone, 'landscape')
  await btn(phone, '字幕').tap()
  await menuReady(phone)
  await shot(phone, 'landscape-subtitles')
  await btn(phone, '标准').tap()
  await phone.keyboard.press('Escape')
  await phone.locator('.menu-scrim').waitFor({ state: 'detached' })
  await phone.setViewportSize({ width: 320, height: 640 })
  await checkControls(phone)
  await shot(phone, 'narrow')
  await phone.emulateMedia({ reducedMotion: 'reduce' })
  await btn(phone, '字幕').tap()
  await menuReady(phone)
  const transition = await phone.locator('.player-menu').evaluate(el => parseFloat(getComputedStyle(el).transitionDuration))
  assert.ok(transition < .01)
  await shot(phone, 'narrow-subtitles')
  await btn(phone, '关闭菜单').tap()
  await phone.emulateMedia({ reducedMotion: 'no-preference' })
  await phone.setViewportSize({ width: 390, height: 844 })
  console.log('PASS preview, double tap, drag, temporary 2x and playlist')
  await phone.locator('video').evaluate(v => { v.currentTime = v.duration - .8 })
  await ready()
  await btn(phone, '播放').tap()
  await phone.locator('.next-card').waitFor()
  await shot(phone, 'next')
  await phone.waitForFunction(() => document.querySelector('.player-top h2')?.textContent.includes('02') &&
    document.querySelector('video')?.currentTime > .2)
  await btn(phone, '暂停').tap()
  await choose('画质', '自动')
  await ready()
  assert.match(await phone.locator('.player-top .badge').innerText(), /720P/)
  await btn(phone, '返回').tap()
  await phone.emulateMedia({ reducedMotion: 'reduce' })
  await btn(phone, '随机播放').tap()
  await phone.waitForFunction(() => document.querySelector('video')?.currentTime > .1)
  assert.equal(await phone.evaluate(() => document.getAnimations().some(a =>
    ['player-controls-in', 'player-enter', 'cover-reveal'].includes(a.animationName))), false)
  await phone.emulateMedia({ reducedMotion: 'no-preference' })
  await btn(phone, '播放列表').tap()
  assert.equal(await btn(phone, '随机').getAttribute('aria-pressed'), 'true')
  assert.equal(await phone.locator('.menu-choice').count(), 2)
  await btn(phone, '关闭菜单').tap()
  await btn(phone, '返回').tap()
  console.log('PASS auto-next countdown, automatic AVI transcode and filtered random queue')
  await testHEVC({ phone, btn, link, shot, audioOnly })
}
