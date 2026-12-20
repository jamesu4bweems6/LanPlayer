<script setup>
import { ref, reactive } from 'vue'
import { FolderOpen, Folder, ArrowUp, HardDrive, LoaderCircle, ChevronRight, Check, Plus } from '@lucide/vue'
import { api, sync, notify, kindNames } from './state'
import Sheet from './Sheet.vue'
const emit = defineEmits(['close'])
const form = reactive({ name: '', root: '', kind: 'video', pin: '' })
const browsing = ref(false)
const listing = ref({ path: '', directories: [] })
const busy = ref(false)
const error = ref('')
const basename = path => path.split(/[\\/]/).filter(Boolean).pop() || path
async function browse(path) {
  error.value = ''
  busy.value = true
  browsing.value = true
  try {
    listing.value = await api('admin/folders?path=' + encodeURIComponent(path))
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
function accept() {
  if (!form.name || form.name === basename(form.root)) form.name = basename(listing.value.path)
  form.root = listing.value.path
  browsing.value = false
  error.value = ''
}
function cancel() {
  if (browsing.value) { browsing.value = false; error.value = '' }
  else emit('close')
}
async function submit() {
  busy.value = true
  error.value = ''
  try {
    await api('admin/libraries', 'POST', form)
    await sync(true)
    emit('close')
    notify('媒体库已添加，正在扫描视频')
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
</script>

<template>
  <Sheet :title="browsing ? '选择视频文件夹' : '添加媒体库'" @close="cancel">
    <template v-if="browsing">
      <div class="path-bar flex">
        <button class="icon" aria-label="上一级" :disabled="busy || !listing.path" @click="browse(listing.parent)"><ArrowUp /></button>
        <span class="grow">{{ listing.path || '此电脑' }}</span>
        <button v-if="listing.path || error" class="btn small" @click="browse('')">磁盘</button>
      </div>
      <div :key="listing.path" class="folder-picker">
        <LoaderCircle v-if="busy" class="spin" />
        <template v-else>
          <button v-for="dir in listing.directories" :key="dir" class="flex" @click="browse(dir)">
            <Folder v-if="listing.path" /><HardDrive v-else />
            <span class="grow truncate">{{ basename(dir) }}</span><ChevronRight />
          </button>
          <p v-if="!listing.directories.length && !error" class="muted">这里没有子文件夹，可选择当前目录。</p>
        </template>
      </div>
      <p v-if="error" class="error">{{ error }}</p>
      <footer class="actions">
        <button class="btn" @click="cancel">返回</button>
        <button class="btn primary" :disabled="busy || !listing.path" @click="accept"><Check /> 选择此文件夹</button>
      </footer>
    </template>
    <form v-else @submit.prevent="submit">
      <label class="field">视频文件夹
        <span class="flex">
          <input v-model.trim="form.root" class="grow" required placeholder="例如 D:\视频" autocomplete="off">
          <button type="button" class="btn" @click="browse(form.root)"><FolderOpen /> 浏览</button>
        </span>
        <small>自动扫描子文件夹，原始视频保持不变。</small>
      </label>
      <label class="field">媒体库名称<input v-model.trim="form.name" required maxlength="60" placeholder="例如 家庭录像"></label>
      <label class="field">访问 PIN（可选）<input v-model="form.pin" type="password" autocomplete="new-password" inputmode="numeric" maxlength="8" pattern="[0-9]{4,8}" placeholder="4 至 8 位数字，留空免验证"></label>
      <div class="field">媒体库类型
        <div class="segments">
          <button v-for="(label, key) in kindNames" :key="key" type="button" :class="{ selected: form.kind === key }"
                  @click="form.kind = key">{{ label }}</button>
        </div>
        <small>{{ form.kind === 'movie' ? '使用竖版海报展示' : '使用横版缩略图展示' }}</small>
      </div>
      <p v-if="error" class="error" role="alert">{{ error }}</p>
      <footer class="actions">
        <button type="button" class="btn" @click="cancel">取消</button>
        <button class="btn primary" :disabled="busy"><Plus /> 添加并扫描</button>
      </footer>
    </form>
  </Sheet>
</template>
