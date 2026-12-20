<script setup>
// Fixed silhouettes keep the welcome panel self-contained and stable on resize.
let seed = 1039
const random = () => (seed = seed * 16807 % 2147483647) / 2147483647
function forest(x1, x2, step, ground, height) {
  const trees = []
  for (let x = x1; x < x2; x += step * (0.5 + random())) {
    const h = height(x) * (0.3 + 0.7 * random())
    trees.push('translate(' + x + ',' + ground(x) + ') scale(' + h / 100 + ')')
  }
  return trees
}
const distant = forest(0, 1000, 6, x => 274 + 8 * Math.sin(x / 54), () => 22)
const near = forest(738, 1010, 14, x => 367 - (x - 738) * 0.32, x => 26 + (x - 738) * 0.64)
const left = forest(0, 426, 12, x => 250 + x * 0.28, x => 20 + (426 - x) * 0.27)
const ripples = Array.from({ length: 70 }, (_, i) => ({
  y: 282 + i * 1.75, x: 605 + (random() - 0.5) * (33 + i * 1.75), w: random() * 50 + 4,
}))
</script>
<template>
  <svg class="landscape" viewBox="0 0 1000 400" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
    <defs>
      <linearGradient id="sky" x2="0" y2="1">
        <stop stop-color="#214c51"/><stop offset=".26" stop-color="#59918a"/>
        <stop offset=".53" stop-color="#f9c583"/><stop offset=".71" stop-color="#ffa465"/>
        <stop offset="1" stop-color="#163a35"/>
      </linearGradient>
      <radialGradient id="sunset">
        <stop stop-color="#fff0ac" stop-opacity=".98"/><stop offset=".55" stop-color="#ffc489" stop-opacity=".4"/>
        <stop offset="1" stop-color="#ffc688" stop-opacity="0"/>
      </radialGradient>
      <linearGradient id="lake" x2="0" y2="1">
        <stop stop-color="#91a782"/><stop offset=".42" stop-color="#45787a"/><stop offset="1" stop-color="#142f30"/>
      </linearGradient>
      <linearGradient id="shade">
        <stop stop-color="#15241f"/><stop offset=".18" stop-color="#15241f" stop-opacity=".86"/>
        <stop offset=".48" stop-color="#15241f" stop-opacity="0"/>
      </linearGradient>
      <path id="pine" d="M0-100 -4-84 -2-85 -8-73 -4-75 -11-61 -6-63 -13-51 -9-52 -16-39 -11-41 -19-25 -14-26 -22-11 -12-15 -20-5 -2-9 -2 2 2 2 2-10 20-4 12-14 23-9 13-25 18-23 10-40 15-38 8-53 13-49 6-64 10-61 4-76 7-73 2-85 4-84Z"/>
    </defs>
    <path fill="url(#sky)" d="M0 0h1000v400H0z"/>
    <ellipse cx="620" cy="185" rx="340" ry="275" fill="url(#sunset)"/>
    <circle cx="626" cy="171" r="55" fill="#fff5be"/>
    <g fill="#ffe5b8" opacity=".42">
      <path d="m310 126 107-12 38 3 26 6 85 5zm360-51 61-9 32 3 53-14 72 3 84 14zm-17 83 35-5 49-3 29 5 55 4z"/>
    </g>
    <path fill="#988f71" d="M0 186 160 155 180 168 280 108 400 173 454 147 537 188 570 179 623 194 690 165 710 170 766 125 793 143 821 140 950 186 1000 165V310H0Z"/>
    <path fill="#517876" d="M0 175 101 192 300 136 344 164 365 161 422 205 455 199 496 217 550 200 600 221 709 202 753 175 794 166 893 90 932 105 1000 60V305H0Z"/>
    <path fill="#325d58" d="M0 125 236 146 357 193 380 189 445 225 474 225 505 241 556 248 666 242 731 223 769 220 834 193 910 181 1000 132V312H0Z"/>
    <path fill="#204b47" d="M0 151 209 176 310 215 401 228 473 252 566 265 711 249 834 223 1000 205V285H0Z"/>
    <g fill="#183f3c">
      <use v-for="t in distant" :key="t" href="#pine" :transform="t"/>
      <path d="M0 269Q210 265 453 270T776 267L1000 249V291H0Z"/>
    </g>
    <path fill="url(#lake)" d="M0 280H1000V400H0Z"/>
    <path fill="#ffda8c" opacity=".24" d="M600 280H649L728 400H515Z"/>
    <g stroke="#ffe7a6" stroke-width="1.6" opacity=".63">
      <path v-for="r in ripples" :key="r.y" :d="'M'+r.x+' '+r.y+'h'+r.w"/>
    </g>
    <g fill="#0d2c29">
      <path d="M0 235Q266 316 466 365L584 400H0ZM1000 272 948 284 858 322 784 344 720 366 641 385 605 400H1000Z"/>
      <use v-for="t in [...left,...near]" :key="t" href="#pine" :transform="t"/>
    </g>
    <g fill="#091f1c">
      <use href="#pine" transform="translate(978 330) scale(3.35)"/>
      <use href="#pine" transform="translate(913 372) scale(2.56)"/>
      <use href="#pine" transform="translate(851 378) scale(1.63)"/>
      <use href="#pine" transform="translate(812 389) scale(1.12)"/>
      <path d="M1000 283 905 325 850 369 690 400H1000Z"/>
    </g>
    <g fill="none" stroke="#224344" stroke-width="2.5" stroke-linecap="round">
      <path d="M498 93q12-1 17 7 4-10 15-12m-82-16q8 0 12 6 1-7 9-9m72-18q7 0 10 4 2-6 10-7"/>
    </g>
    <path fill="url(#shade)" d="M0 0h1000v400H0Z"/>
  </svg>
</template>
