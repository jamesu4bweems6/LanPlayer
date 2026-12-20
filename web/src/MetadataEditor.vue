<script setup>
import { reactive, ref, onBeforeUnmount } from 'vue'
import { ImagePlus, RotateCcw, Check, Film } from '@lucide/vue'
import { api, cover, sync, notify } from './state'
import Sheet from './Sheet.vue'

const props = defineProps({ item: Object })
const emit = defineEmits(['close', 'saved'])
const fields = ['title', 'year', 'genre', 'rating', 'plot']
const form = reactive(Object.fromEntries(fields.map(key => [key, props.item[key] || ''])))
const preview = ref('')
const image = ref()
const error = ref('')
const busy = ref(false)
const base = 'admin/videos/' + props.item.id + '/'
function pick(e) {
  error.value = ''
  const file = e.target.files?.[0]
  if (!file) return
  if (file.size > 12 * 1024 * 1024) { error.value = '图片不能超过 12 MB'; return }
  if (preview.value) URL.revokeObjectURL(preview.value)
  image.value = file
  preview.value = URL.createObjectURL(file)
}
onBeforeUnmount(() => { if (preview.value) URL.revokeObjectURL(preview.value) })
async function save(reset) {
  if (busy.value) return
  busy.value = true
  error.value = ''
  try {
    if (reset) {
      await api(base + reset, 'DELETE')
    } else {
      if (image.value) await api(base + 'poster', 'PUT', image.value)
      if (fields.some(key => form[key] !== (props.item[key] || ''))) await api(base + 'metadata', 'PUT', form)
    }
    await sync(true)
    notify(reset ? '已恢复自动读取，扫描后更新' : '影片资料已保存')
    emit('saved')
  } catch (e) { error.value = e.message }
  finally { busy.value = false }
}
</script>

<template>
  <Sheet title="编辑影片资料" @close="emit('close')">
    <form @submit.prevent="save('')">
      <div class="poster-editor flex">
        <img v-if="item.cover || preview" :src="preview || cover(item)" alt="海报预览">
        <Film v-else :size="48" />
        <div class="grow">
          <label class="btn small"><ImagePlus /> 选择海报
            <input type="file" accept="image/jpeg,image/png,image/webp" hidden @change="pick">
          </label>
          <small>JPG、PNG 或 WebP，最大 12 MB</small>
          <button v-if="item.hasPoster" class="text-link" type="button" :disabled="busy" @click="save('poster')">恢复自动海报</button>
        </div>
      </div>
      <label class="field">视频名称<input v-model.trim="form.title" required maxlength="180"></label>
      <div class="form-pair">
        <label class="field">年份<input v-model.trim="form.year" maxlength="12" placeholder="2026"></label>
        <label class="field">评分<input v-model.trim="form.rating" maxlength="12" placeholder="8.5"></label>
      </div>
      <label class="field">类型<input v-model.trim="form.genre" maxlength="180" placeholder="例如 纪录片、旅行"></label>
      <label class="field">简介<textarea v-model.trim="form.plot" rows="4" maxlength="3000" placeholder="添加一段影片介绍"></textarea></label>
      <small>手动资料优先于同名 NFO 或 JSON，原文件保持不变。</small>
      <p v-if="error" class="error">{{ error }}</p>
      <footer class="actions">
        <button v-if="item.manual" class="btn" type="button" :disabled="busy" @click="save('metadata')"><RotateCcw /> 恢复自动资料</button>
        <button class="btn primary" :disabled="busy"><Check /> 保存资料</button>
      </footer>
    </form>
  </Sheet>
</template>
