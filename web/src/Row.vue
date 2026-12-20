<script setup>
import { ref, onMounted, onUpdated, onUnmounted } from 'vue'
import { ChevronRight, ChevronLeft } from '@lucide/vue'
defineProps({ title: String, to: String, shape: String })
const row = ref()
const left = ref(false)
const right = ref(false)
function measure() {
  const el = row.value
  if (!el) return
  left.value = el.scrollLeft > 1
  right.value = el.scrollWidth - el.clientWidth - el.scrollLeft > 1
}
const observer = new ResizeObserver(measure)
onMounted(() => observer.observe(row.value))
onUpdated(measure)
onUnmounted(() => observer.disconnect())
function move(dir) {
  row.value.scrollBy({ left: dir * row.value.clientWidth * 0.86, behavior: 'smooth' })
}
</script>
<template>
  <section class="media-row">
    <div class="section-title flex">
      <a :href="to" class="flex"><h2>{{ title }}</h2><ChevronRight :size="19" /></a>
      <div class="grow"></div>
      <div v-if="left || right" class="row-arrows desktop">
        <button class="icon" aria-label="向左滚动" :disabled="!left" @click="move(-1)"><ChevronLeft /></button>
        <button class="icon" aria-label="向右滚动" :disabled="!right" @click="move(1)"><ChevronRight /></button>
      </div>
    </div>
    <div ref="row" class="rail" :class="shape" @scroll.passive="measure"><slot /></div>
  </section>
</template>
