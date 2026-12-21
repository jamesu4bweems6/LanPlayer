<script setup>
import { reactive, ref } from 'vue'
import { Check } from '@lucide/vue'
import { api, kindNames } from './state'
import Sheet from './Sheet.vue'

const props = defineProps({ library: Object })
const emit = defineEmits(['saved', 'close'])
const form = reactive({ name: props.library.name, kind: props.library.kind })
const pin = ref('')
const remove = ref(false)
const error = ref('')
const busy = ref(false)
async function save() {
  busy.value = true
  try {
    await api('admin/libraries/' + props.library.id, 'PUT', { ...form, pin: remove.value ? '' : pin.value || null })
    emit('saved')
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
</script>
<template>
  <Sheet title="编辑媒体库" @close="emit('close')">
    <form @submit.prevent="save">
      <small>{{ library.root }}</small>
      <label class="field">媒体库名称<input v-model.trim="form.name" required maxlength="60"></label>
      <label class="field">展示类型<select v-model="form.kind">
        <option v-for="(name, key) in kindNames" :key="key" :value="key">{{ name }}</option>
      </select></label>
      <label v-if="!remove" class="field">{{ library.protected ? '更换 PIN' : '设置 PIN' }}
        <input v-model="pin" type="password" autocomplete="new-password" pattern="[0-9]{4,8}" maxlength="8" inputmode="numeric" placeholder="4 至 8 位数字，留空保持不变">
      </label>
      <label v-if="library.protected" class="choice"><input v-model="remove" type="checkbox">移除现有 PIN</label>
      <small>设置 PIN 后访客看不到此库。普通用户需获得访问权限并输入 PIN，管理员可直接访问。</small>
      <p v-if="error" class="error">{{ error }}</p>
      <footer class="actions">
        <button type="button" class="btn" @click="emit('close')">取消</button>
        <button class="btn primary" :disabled="busy"><Check /> 保存媒体库</button>
      </footer>
    </form>
  </Sheet>
</template>
