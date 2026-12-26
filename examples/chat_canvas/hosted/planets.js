'use strict'
// Ink contours, a tilted orbit and three distinct surface sketches.
// Only local palette values enter the drawing. Labels use textContent.
function planetArt(name){
  const seed=Array.from(name).reduce((n,c)=>(n*31+c.codePointAt(0))>>>0,0)
  const colors=['#e27958','#5ac5bc','#c490cf','#e8bc65','#80acdf','#b9cb72']
  const ink='#0b2032',paper='#ffe6b1'
  const textures=[
    '<path d="M38 40Q58 50 100 30M35 49Q60 59 108 39M39 65Q69 72 108 57M50 77Q77 85 99 70" fill="none" stroke="#fff1bd" stroke-width="6"/>',
    '<path d="M35 30L62 22 68 36 59 43 71 52 63 58 61 73 50 63 51 52 33 47ZM99 21L81 37 91 43 108 38ZM106 52L81 59 83 68 96 73 105 65Z" fill="#ffe7a6"/>',
    '<g fill="#142636" fill-opacity=".22"><ellipse cx="53" cy="41" rx="10" ry="8"/><ellipse cx="87" cy="65" rx="13" ry="8"/><circle cx="86" cy="32" r="5"/><circle cx="62" cy="68" r="4"/></g>'
  ]
  const key='planet'+seed
  const art=node('div','world-art')
  art.setAttribute('aria-hidden','true')
  art.style.setProperty('--world-position', ['0% 0%','100% 0%','0% 100%','100% 100%'][seed%4])
  art.innerHTML=`<svg viewBox="0 0 146 105" aria-hidden="true" stroke="${ink}" stroke-linejoin="round" stroke-linecap="round" stroke-width="2">
    <defs><clipPath id="${key}"><circle cx="72" cy="51" r="35"/></clipPath></defs>
    <g fill="none" stroke="${paper}" stroke-width="1.3"><path d="M17 21l3 6 6 1-6 2-2 6-2-6-5-1 5-2zM114 77l2 4 5 1-5 1-2 5-1-5-4-1 4-1z"/><ellipse cx="72" cy="52" rx="68" ry="17" transform="rotate(-22 72 52)" stroke-dasharray="5 6"/></g>
    <path d="M40 34C51 12 83 8 99 27C119 48 106 80 83 86C53 95 25 64 40 34Z" fill="${colors[seed%colors.length]}" stroke="${paper}" stroke-width="1.8"/>
    <g clip-path="url(#${key})" transform="rotate(${seed%35-17} 72 51)">${textures[(seed>>5 & 15)%3]}
    <path fill="${ink}" opacity=".34" d="M87 11Q107 78 31 64L59 99 112 94 122 37Z"/>
    <path d="M82 81l8-10m-2 8 8-11m-1 7 9-13m-2 6 6-10" stroke-width="1"/></g>
    <path d="M45 39Q50 26 65 22M69 21l4-1" stroke="#fff5d5" stroke-width="3" fill="none"/>
    ${seed%3===0?'<path d="M36 59Q-9 98 86 55Q152 24 106 25L103 21Q169 11 86 62Q-23 112 35 54Z" fill="#f6cf8d"/>':''}
    <path d="M115 27L134 12 128 33 123 27Z" fill="#fc6454" stroke="#ffe6b1" stroke-width="1.3"/>
    </svg>`
  return art
}
