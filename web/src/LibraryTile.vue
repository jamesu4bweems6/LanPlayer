<script setup>
import { Film, Tv, Clapperboard, LockKeyhole } from '@lucide/vue'
defineProps({ library: Object })
const icons = { movie: Film, tv: Tv, video: Clapperboard }
</script>
<template>
  <a class="lib-tile" :class="'tone-' + (library.id - 1) % 5" :href="'#lib/' + library.id">
    <component :is="icons[library.kind]" class="tile-art" :stroke-width="1.15" />
    <component :is="library.locked ? LockKeyhole : icons[library.kind]" :size="25" />
    <div class="tile-bottom">
      <strong class="truncate">{{ library.name }}</strong>
      <span>{{ library.locked ? '输入 PIN 解锁' : library.count + ' 个视频' }}</span>
    </div>
  </a>
</template>
