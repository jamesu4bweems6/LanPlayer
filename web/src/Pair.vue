<script setup>
import { ref } from 'vue'
import { Link2, LoaderCircle } from '@lucide/vue'
import { api, session } from './state'
import Landscape from './Landscape.vue'

const code = ref('')
const name = ref(/iPhone|iPad|Android|Windows|Macintosh/i.exec(navigator.userAgent)?.[0] || '我的设备')
const error = ref('')
const busy = ref(false)
async function connect() {
  if (busy.value) return
  busy.value = true
  error.value = ''
  try {
    await api('pair', 'POST', { code: code.value, name: name.value.trim() })
    await session()
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
</script>

<template>
  <main class="center-screen pairing">
    <form class="pair-box panel" @submit.prevent="connect">
      <div class="pair-hero"><Landscape /><div class="brand"><img src="/logo.svg" alt="">LanPlayer</div></div>
      <div class="pair-body">
        <h1>配对这台设备</h1>
        <p class="muted">在 Windows 主机的「连接手机」中生成配对码，在这里输入即可观看。</p>
        <label class="field">设备名称<input v-model="name" required maxlength="40" autocomplete="off"></label>
        <label class="field">6 位配对码
          <input class="pin" :value="code" maxlength="6" inputmode="numeric" pattern="[0-9]{6}" required
                 autocomplete="one-time-code" placeholder="000000" @input="code = $event.target.value.replace(/\D/g, '')">
        </label>
        <p v-if="error" class="error" role="alert">{{ error }}</p>
        <button class="btn primary big" :disabled="code.length !== 6 || !name.trim() || busy">
          <LoaderCircle v-if="busy" class="spin" /><Link2 v-else /> 配对并进入
        </button>
      </div>
    </form>
  </main>
</template>
