<script setup>
import { nextTick, onMounted, onUnmounted, ref, shallowRef } from 'vue'
import { House, LibraryBig, History, Settings, Search, LogIn, RefreshCw, LoaderCircle, WifiOff, Heart } from '@lucide/vue'
import { app, route, updateRoute, session, sync, notify } from './state'
import Home from './Home.vue'
import Browse from './Browse.vue'
import Details from './Details.vue'
import Player from './Player.vue'
import SettingsPage from './SettingsPage.vue'
import Auth from './Auth.vue'
import NewLibrary from './NewLibrary.vue'
import Sheet from './Sheet.vue'
import AdminDashboard from './AdminDashboard.vue'

const nav = [
  ['home', House, '首页'], ['libraries', LibraryBig, '媒体库'],
  ['favorites', Heart, '收藏'], ['history', History, '观看记录'], ['settings', Settings, '设置'],
]
const scrolled = ref(false)
const confirmError = ref('')
const scrolls = new Map()
history.scrollRestoration = 'manual'
function onScroll() { scrolled.value = scrollY > 12 }

// Preserve the exact row, pagination and scroll position until the player closes.
const catalog = shallowRef(route.value)
let playLink, origin, transition
const openingCover = ref(null)
const returnTarget = ref(null)
function rememberPlay(event) {
  if (event.button || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
  playLink = event.target.closest('a[href^="#play/"]')
}

function navigate(event) {
  const hash = location.hash
  const link = playLink
  playLink = null
  if (transition) {
    transition.skipTransition()
    transition = null
    openingCover.value = returnTarget.value = null
  }
  if (hash.slice(1) === route.value.raw) return
  const motion = document.startViewTransition && !matchMedia('(prefers-reduced-motion: reduce)').matches
  const previous = origin
  origin = null
  if (route.value.page === 'play' && !hash.startsWith('#play/')) {
    returnToCover(hash, previous?.hash === hash ? previous : null, motion)
    return
  }
  if (!hash.startsWith('#play/') || route.value.page === 'play') {
    changePage()
    return
  }

  // Name just the clicked cover, even if this video appears in several rows.
  const frame = link?.closest('.frame')
  const details = link?.closest('.details')
  const source = frame ? frame.querySelector('img') : details?.querySelector('.detail-poster') || details?.querySelector('.backdrop img')
  const image = link?.hash === hash && source?.naturalWidth && source.naturalHeight ? source : null
  if (image) {
    const rail = image.closest('.rail')
    origin = { hash: new URL(event.oldURL).hash, image, rail, left: rail?.scrollLeft, top: scrollY }
  }
  if (!motion) {
    changePage()
    return
  }
  if (image) image.style.viewTransitionName = 'play-cover'
  const entering = document.startViewTransition(async () => {
    if (location.hash !== hash) return
    openingCover.value = image && { src: image.currentSrc || image.src, ratio: image.naturalWidth / image.naturalHeight }
    changePage()
    // Capture the mounted player without waiting for metadata or the first frame.
    await nextTick()
  })
  transition = entering
  entering.finished.finally(() => {
    if (image) image.style.viewTransitionName = ''
    if (transition !== entering) return
    transition = null
    openingCover.value = null
  })
}

function returnToCover(hash, from, motion) {
  const video = document.querySelector('.player video')
  const canShrink = motion && from?.image.isConnected && video?.readyState >= 2 &&
    video.videoWidth && video.videoHeight && !video.error && !document.fullscreenElement
  const ratio = canShrink ? video.videoWidth / video.videoHeight : 0
  const reveal = async () => {
    if (location.hash !== hash) return
    changePage(from)
    await nextTick()
    if (!from || location.hash !== hash) return
    if (from.rail) from.rail.scrollTo({ left: from.left, behavior: 'instant' })
    window.scrollTo({ top: from.top, behavior: 'instant' })
    if (!canShrink) return
    let { left, top, width, height } = from.image.getBoundingClientRect()
    if (!width || !height || left >= innerWidth || top >= innerHeight || left + width <= 0 || top + height <= 0) return
    // A portrait details backdrop can be taller than the entire source picture.
    if (from.image.closest('.backdrop')) {
      const fit = Math.min(width / ratio, height)
      left += (width - fit * ratio) / 2
      top += (height - fit) / 2
      width = fit * ratio
      height = fit
    }
    returnTarget.value = { left: left + 'px', top: top + 'px', width: width + 'px', height: height + 'px' }
    await nextTick()
  }
  const refreshOrigin = () => {
    if (from && location.hash === hash) app.refresh++
  }
  if (!motion) {
    reveal().then(refreshOrigin)
    return
  }
  if (canShrink) {
    // Capture only the displayed video, excluding controls and letterboxing.
    video.pause()
    video.style.setProperty('--frame-ratio', ratio)
    video.classList.add('returning')
  }
  const leaving = document.startViewTransition(reveal)
  transition = leaving
  leaving.finished.finally(() => {
    video?.classList.remove('returning')
    if (transition !== leaving) return
    transition = null
    returnTarget.value = null
    refreshOrigin()
  })
}

function changePage(from) {
  scrolls.set(route.value.raw, scrollY)
  const previous = history.state
  if (!previous) history.replaceState({ internal: true }, '')
  updateRoute()
  if (from) return
  if (!origin) catalog.value = route.value
  const top = previous ? (scrolls.get(route.value.raw) || 0) : 0
  window.scrollTo(0, 0)
  if (top > 0) {
    const key = route.value.raw
    let tries = 0
    function restore() {
      if (key !== route.value.raw) return
      window.scrollTo(0, top)
      if (scrollY < top - 1 && tries++ < 16) requestAnimationFrame(restore)
    }
    nextTick(restore)
  }
}

async function confirm() {
  const pending = app.confirm
  if (!pending || pending.busy) return
  pending.busy = true
  try {
    await pending.action()
    app.confirm = null
    confirmError.value = ''
  } catch (e) { confirmError.value = e.message }
  finally { pending.busy = false }
}

let poll
async function refresh() {
  clearTimeout(poll)
  try {
    if (!document.hidden && !app.authorized && !app.offline) {
      await session()
    } else if (!document.hidden && app.authorized && route.value.page !== 'play' && !transition) {
      await sync()
      app.offline = ''
    }
  } catch (e) { if (app.authorized) notify(e.message) }
  poll = setTimeout(refresh, app.scan.running ? 1800 : 10000)
}
onMounted(async () => {
  history.replaceState({ internal: !!history.state?.internal }, '')
  window.addEventListener('hashchange', navigate)
  window.addEventListener('scroll', onScroll, { passive: true })
  document.addEventListener('visibilitychange', refresh)
  await session()
  poll = setTimeout(refresh, 2000)
})
onUnmounted(() => {
  clearTimeout(poll)
  window.removeEventListener('hashchange', navigate)
  window.removeEventListener('scroll', onScroll)
  document.removeEventListener('visibilitychange', refresh)
})
</script>

<template>
  <main v-if="!app.ready" class="center-screen"><LoaderCircle class="spin" /></main>
  <main v-else-if="app.offline" class="center-screen">
    <WifiOff :size="36" /><p>{{ app.offline }}</p>
    <button class="btn" @click="session"><RefreshCw /> 重试</button>
  </main>
  <Transition v-else-if="!app.authorized || app.modal === 'auth'" name="dialog" mode="out-in">
    <Auth />
  </Transition>
  <template v-else>
    <Player v-if="route.page === 'play'" :key="route.raw" :opening-cover="openingCover" />
    <header v-else class="topbar" :class="{ scrolled }">
      <div class="shell flex">
        <a class="brand" href="#home"><img src="/logo.svg" alt="">LanPlayer</a>
        <nav class="desktop">
          <a v-for="[to, icon, title] of nav.slice(0, 4)" :key="to" :href="'#' + to"
             :class="{ active: route.page === to || (to === 'libraries' && route.page === 'lib') }">
            <component :is="icon" />{{ title }}
          </a>
        </nav>
        <div class="grow"></div>
        <a href="#search" class="icon" aria-label="搜索" title="搜索" :class="{ accent: route.page === 'search' }"><Search /></a>
        <button v-if="!app.authenticated" class="login-link" aria-label="登录" @click="app.modal = 'auth'">
          <LogIn /><span>登录</span>
        </button>
        <a href="#settings" class="icon desktop" aria-label="设置" title="设置"
           :class="{ accent: route.page === 'settings' }"><Settings /></a>
      </div>
    </header>
    <main v-if="catalog.page !== 'play'" class="shell main" :inert="route.page === 'play'" @click="rememberPlay">
      <a v-if="app.scan.running" href="#settings" class="scanning">
        <RefreshCw class="spin" :size="15" /> 正在扫描 {{ app.scan.library }}
        <span v-if="app.scan.total"> · {{ app.scan.done }} / {{ app.scan.total }}</span>
      </a>
      <Transition name="route" mode="out-in">
        <div :key="catalog.raw + ':' + app.user.id" class="route-view">
          <Home v-if="catalog.page === 'home'" />
          <AdminDashboard v-else-if="catalog.page === 'admin' && app.user.admin" />
          <SettingsPage v-else-if="catalog.page === 'settings' || catalog.page === 'admin'" />
          <Details v-else-if="catalog.page === 'item'" />
          <Browse v-else />
        </div>
      </Transition>
    </main>
    <div v-if="returnTarget" aria-hidden="true" class="player-return-target" :style="returnTarget" />
    <nav v-if="route.page !== 'play'" class="bottom mobile">
      <a v-for="[to, icon, title] of nav" :key="to" :href="'#' + to"
         :class="{ active: route.page === to || (to === 'libraries' && route.page === 'lib') }">
        <component :is="icon" />{{ title }}
      </a>
    </nav>
    <Transition name="dialog">
      <NewLibrary v-if="app.modal === 'library' && app.user.admin" @close="app.modal = ''" />
    </Transition>
    <Transition name="dialog">
      <Sheet v-if="app.confirm" :title="app.confirm.title" @close="app.confirm = null; confirmError = ''">
        <p class="muted">{{ app.confirm.description }}</p>
        <p v-if="confirmError" class="error">{{ confirmError }}</p>
        <footer class="actions">
          <button class="btn" @click="app.confirm = null; confirmError = ''">取消</button>
          <button class="btn danger" :disabled="app.confirm.busy" @click="confirm">{{ app.confirm.button }}</button>
        </footer>
      </Sheet>
    </Transition>
  </template>
  <Transition name="fade"><div v-if="app.message" role="status" class="toast">{{ app.message }}</div></Transition>
</template>
