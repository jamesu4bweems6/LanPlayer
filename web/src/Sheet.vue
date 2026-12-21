<script setup>
import { onMounted, onUnmounted, ref } from 'vue'
import { X } from '@lucide/vue'

defineProps({ title: String })
const emit = defineEmits(['close'])
const dialog = ref()
onMounted(() => dialog.value.showModal())
onUnmounted(() => { if (dialog.value?.open) dialog.value.close() })
</script>

<template>
  <dialog ref="dialog" :aria-label="title" @cancel.prevent="emit('close')" @click.self="emit('close')">
    <div class="sheet">
      <header class="flex">
        <h2 class="grow">{{ title }}</h2>
        <button class="icon" aria-label="关闭" @click="emit('close')"><X /></button>
      </header>
      <slot />
    </div>
  </dialog>
</template>
