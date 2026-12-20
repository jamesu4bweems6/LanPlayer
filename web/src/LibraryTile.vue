<script setup>
import { Film, Tv, Clapperboard } from '@lucide/vue'
defineProps({ library: Object })
const icons = { movie: Film, tv: Tv, video: Clapperboard }
</script>
<template>
  <a class="lib-tile" :class="'tone-' + (library.id - 1) % 5" :href="'#lib/' + library.id">
    <component :is="icons[library.kind]" class="tile-art" :stroke-width="1.15" />
    <component :is="icons[library.kind]" :size="25" />
    <div class="tile-bottom">
      <strong class="truncate">{{ library.name }}</strong>
      <span>{{ library.count }} 个视频</span>
    </div>
  </a>
</template>
