import { api } from './state'

let pending
const natural = new Intl.Collator('zh-CN', { numeric: true, sensitivity: 'base' })

export function shuffled(items) {
  const list = items.slice()
  for (let i = list.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1))
    ;[list[i], list[j]] = [list[j], list[i]]
  }
  return list
}

export async function launchQueue(params, random) {
  params.set('queue', 'tree')
  const items = await api('videos?' + params)
  if (!items.length) throw new Error('当前范围内没有可播放的视频')
  if (params.get('sort') === 'title') items.sort((a, b) => natural.compare(a.title, b.title) || a.id - b.id)
  const order = random ? shuffled(items) : items
  pending = { items, order, random }
  location.hash = 'play/' + order[0].id + '?list=1'
}

export async function initialQueue(item, fromList) {
  const queue = pending
  pending = undefined
  if (fromList && queue?.order[0].id === item.id) return queue
  const params = new URLSearchParams({ lib: item.library, folder: item.folder, queue: 'folder' })
  const items = await api('videos?' + params)
  items.sort((a, b) => natural.compare(a.title, b.title) || a.id - b.id)
  return { items, order: items, random: false }
}
