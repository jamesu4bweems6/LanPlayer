<script setup>
import { computed, ref } from 'vue'
import { Eye, EyeOff, LoaderCircle, LogIn, RefreshCw, ShieldCheck, UserPlus } from '@lucide/vue'
import { api, app, session } from './state'
import Landscape from './Landscape.vue'

const signup = ref(false)
const registering = computed(() => !app.registered || signup.value)
const localOnly = computed(() => app.localSetup && !app.host)
const username = ref('')
const password = ref('')
const showPassword = ref(false)
const error = ref('')
const busy = ref(false)

function switchMode() {
  signup.value = !signup.value
  password.value = ''
  showPassword.value = false
  error.value = ''
}
async function submit() {
  if (busy.value) return
  busy.value = true
  error.value = ''
  try {
    await api(registering.value ? 'register' : 'login', 'POST', {
      username: username.value.trim(), password: password.value,
    })
    await session()
    app.modal = ''
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
</script>

<template>
  <main class="center-screen auth-screen">
    <section class="panel auth-box">
      <div class="auth-hero"><Landscape /><div class="brand"><img src="/logo.svg" alt="">LanPlayer</div></div>
      <div v-if="localOnly" class="auth-body">
        <h1>等待主机完成升级</h1>
        <p class="muted">请先在主机上设置管理员账户，然后在此登录。</p>
        <button class="btn" @click="session"><RefreshCw /> 刷新</button>
      </div>
      <form v-else class="auth-body" @submit.prevent="submit">
        <template v-if="!app.registered">
          <h1>{{ app.localSetup ? '设置管理员账户' : '创建管理员账户' }}</h1>
          <p class="muted">{{ app.localSetup ? '为原有主机账户设置用户名和密码，保留媒体库、收藏和观看记录。' : '首个注册的账户将成为管理员，可以管理媒体库、用户和登录要求。' }}</p>
        </template>
        <template v-else>
          <h1>{{ signup ? '注册账户' : '登录 LanPlayer' }}</h1>
          <p class="muted">{{ signup ? '注册后，请联系管理员为你分配媒体库。' : '登录后即可同步收藏和观看进度。' }}</p>
        </template>
        <label class="field">用户名
          <input v-model="username" name="username" required maxlength="32" autocapitalize="none" autocomplete="username" placeholder="请输入用户名">
        </label>
        <div class="field">
          <label for="auth-password">密码</label>
          <div class="password-box">
            <input id="auth-password" v-model="password" name="password" required minlength="8" maxlength="128"
                   :type="showPassword ? 'text' : 'password'" :autocomplete="registering ? 'new-password' : 'current-password'"
                   :placeholder="registering ? '8 至 128 个字符' : '请输入密码'">
            <button type="button" class="icon" :aria-label="showPassword ? '隐藏密码' : '显示密码'" @click="showPassword = !showPassword">
              <EyeOff v-if="showPassword" /><Eye v-else />
            </button>
          </div>
        </div>
        <p v-if="error" class="error" role="alert">{{ error }}</p>
        <button class="btn primary big" :disabled="busy || !username.trim() || !password">
          <LoaderCircle v-if="busy" class="spin" />
          <ShieldCheck v-else-if="!app.registered" /><UserPlus v-else-if="signup" /><LogIn v-else />
          {{ !app.registered ? '创建管理员并进入' : signup ? '注册并进入' : '登录' }}
        </button>
        <div v-if="app.registered" class="auth-options">
          <button type="button" :disabled="busy" @click="switchMode">{{ signup ? '返回登录' : '注册账户' }}</button>
          <button v-if="app.authorized" type="button" :disabled="busy" @click="app.modal = ''">返回浏览</button>
        </div>
      </form>
    </section>
  </main>
</template>
