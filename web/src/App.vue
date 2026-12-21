<script setup>
import { nextTick, onMounted, onUnmounted, ref } from 'vue'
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

function navigate() {
  if (location.hash.slice(1) === route.value.raw) return
  scrolls.set(route.value.raw, scrollY)
  const previous = history.state
  if (!previous) history.replaceState({ internal: true }, '')
  updateRoute()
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
    } else if (!document.hidden && app.authorized && route.value.page !== 'play') {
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
  <Player v-else-if="route.page === 'play'" :key="route.raw" />
  <template v-else>
    <header class="topbar" :class="{ scrolled }">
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
    <main class="shell main">
      <a v-if="app.scan.running" href="#settings" class="scanning">
        <RefreshCw class="spin" :size="15" /> 正在扫描 {{ app.scan.library }}
        <span v-if="app.scan.total"> · {{ app.scan.done }} / {{ app.scan.total }}</span>
      </a>
      <Transition name="route" mode="out-in">
        <div :key="route.raw + ':' + app.user.id" class="route-view">
          <Home v-if="route.page === 'home'" />
          <AdminDashboard v-else-if="route.page === 'admin' && app.user.admin" />
          <SettingsPage v-else-if="route.page === 'settings' || route.page === 'admin'" />
          <Details v-else-if="route.page === 'item'" />
          <Browse v-else />
        </div>
      </Transition>
    </main>
    <nav class="bottom mobile">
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
