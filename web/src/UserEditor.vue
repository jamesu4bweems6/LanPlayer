<script setup>
import { reactive, ref } from 'vue'
import { Check } from '@lucide/vue'
import { api } from './state'
import Sheet from './Sheet.vue'

const props = defineProps({ user: Object, libraries: Array })
const emit = defineEmits(['close', 'saved'])
const form = reactive({ name: '', enabled: true, all: false, transcode: true, ...props.user, password: '', libraries: props.user.libraries?.slice() || [] })
const error = ref('')
const busy = ref(false)
async function save() {
  error.value = ''
  busy.value = true
  try {
    await api('admin/users' + (form.id ? '/' + form.id : ''), form.id ? 'PUT' : 'POST', form)
    emit('saved')
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
</script>
<template>
  <Sheet :title="form.id ? '编辑用户' : '添加用户'" @close="emit('close')">
    <form @submit.prevent="save">
      <label class="field">用户名<input v-model.trim="form.name" required maxlength="32" autocomplete="username" placeholder="例如 小明"></label>
      <label class="field">{{ form.hasPassword ? '重置密码' : '密码' }}
        <input v-model="form.password" :required="!form.hasPassword" minlength="8" maxlength="128" type="password"
               autocomplete="new-password" :placeholder="form.hasPassword ? '留空保留原密码' : '8 至 128 个字符'">
        <small v-if="form.hasPassword">输入新密码后，{{ form.admin ? '其他设备' : '该用户的所有设备' }}将退出登录。</small>
      </label>
      <label v-if="!form.admin" class="choice"><input v-model="form.enabled" type="checkbox">允许此用户访问</label>
      <label class="choice"><input v-model="form.transcode" type="checkbox">允许转封装和实时转码</label>
      <h3>媒体库权限</h3>
      <label class="choice"><input v-model="form.all" type="checkbox" :disabled="form.admin">全部媒体库（含以后添加的库）</label>
      <div v-if="!form.all" class="grant-list">
        <label v-for="l in libraries" :key="l.id" class="choice"><input v-model="form.libraries" type="checkbox" :value="l.id">{{ l.name }}</label>
        <small v-if="!form.libraries.length">未选择任何媒体库，此用户暂时无法观看视频。</small>
      </div>
      <small>修改权限后，已解锁的媒体库需要重新输入 PIN。管理员账户始终可以访问全部媒体库。</small>
      <p v-if="error" class="error">{{ error }}</p>
      <footer class="actions">
        <button type="button" class="btn" @click="emit('close')">取消</button>
        <button class="btn primary" :disabled="busy"><Check /> 保存用户</button>
      </footer>
    </form>
  </Sheet>
</template>
