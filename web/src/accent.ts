/** Cor de destaque escolhida pelo usuário. Sem escolha, o app é preto e branco (design-system.css). */
/** Disparado quando tema ou cor mudam, para os controles na tela relerem o valor salvo. */
export const PREFS_EVENT = 'calc3d:prefs'
export const ACCENT_KEY = 'calc3d.web.accent'

export const ACCENT_PRESETS: { name: string; hex: string | null }[] = [
  { name: 'Preto e branco', hex: null },
  { name: 'Terracota', hex: '#C2410C' },
  { name: 'Azul', hex: '#2563EB' },
  { name: 'Verde', hex: '#15803D' },
  { name: 'Roxo', hex: '#7C3AED' },
  { name: 'Rosa', hex: '#DB2777' },
]

const NEUTRAL = { light: '#1c1c1a', dark: '#f2f1ee', onLight: '#ffffff', onDark: '#161614' }
const BG_LIGHT = 0xffffff
const BG_DARK = 0x161614

/** `#RRGGBB` em maiúsculas, ou null se o texto não for uma cor de 6 dígitos. */
export function normalizeHex(text: string): string | null {
  const m = /^#?([0-9a-f]{6})$/i.exec(text.trim())
  return m ? `#${m[1].toUpperCase()}` : null
}

const toHex = (n: number) => `#${n.toString(16).padStart(6, '0')}`

function luminance(hex: number): number {
  const lin = (shift: number) => {
    const c = ((hex >> shift) & 0xff) / 255
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  }
  return 0.2126 * lin(16) + 0.7152 * lin(8) + 0.0722 * lin(0)
}

export function contrast(a: number, b: number): number {
  const [la, lb] = [luminance(a), luminance(b)]
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
}

function mix(a: number, b: number, t: number): number {
  const ch = (shift: number) => {
    const x = (a >> shift) & 0xff
    const y = (b >> shift) & 0xff
    return Math.round(x + (y - x) * t)
  }
  return (ch(16) << 16) | (ch(8) << 8) | ch(0)
}

/** Aproxima a cor de `target` até ter contraste ≥ 4,5 contra o fundo. */
function adjust(color: number, bg: number, target: number): number {
  let result = color
  for (let t = 0.05; contrast(result, bg) < 4.5 && t <= 1.0001; t += 0.05) result = mix(color, target, t)
  return result
}

const readableText = (bg: number) => (contrast(0xffffff, bg) >= contrast(0x161614, bg) ? 0xffffff : 0x161614)

/** Destaque e texto-sobre-destaque para cada modo (mesma regra do app do Mac e do iPhone). */
export function resolveAccent(hex: string | null) {
  const n = hex ? normalizeHex(hex) : null
  if (!n) return NEUTRAL
  const base = parseInt(n.slice(1), 16)
  const light = adjust(base, BG_LIGHT, 0x000000)
  const dark = adjust(base, BG_DARK, 0xffffff)
  return { light: toHex(light), dark: toHex(dark), onLight: toHex(readableText(light)), onDark: toHex(readableText(dark)) }
}

export function loadAccent(): string | null {
  try {
    const v = localStorage.getItem(ACCENT_KEY)
    return v ? normalizeHex(v) : null
  } catch {
    return null
  }
}

const STYLE_ID = 'calc3d-accent'

/** Aplica a cor (null = preto e branco) com uma folha de estilo que respeita claro/escuro. */
export function applyAccent(hex: string | null) {
  document.getElementById(STYLE_ID)?.remove()
  if (!normalizeHex(hex ?? '')) return
  const c = resolveAccent(hex)
  const light = `--c-accent:${c.light};--c-on-accent:${c.onLight};`
  const dark = `--c-accent:${c.dark};--c-on-accent:${c.onDark};`
  const style = document.createElement('style')
  style.id = STYLE_ID
  style.textContent =
    `:root{${light}}` +
    `@media (prefers-color-scheme: dark){:root:not([data-theme='light']){${dark}}}` +
    `:root[data-theme='dark']{${dark}}`
  document.head.appendChild(style)
}

export function saveAccent(hex: string | null) {
  try {
    if (hex) localStorage.setItem(ACCENT_KEY, hex)
    else localStorage.removeItem(ACCENT_KEY)
  } catch { /* sem armazenamento: vale só nesta sessão */ }
  applyAccent(hex)
  window.dispatchEvent(new Event(PREFS_EVENT))
}
