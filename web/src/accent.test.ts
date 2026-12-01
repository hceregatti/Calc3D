import { describe, expect, it } from 'vitest'
import { contrast, normalizeHex, resolveAccent } from './accent'

describe('accent', () => {
  it('padrão é preto e branco', () => {
    expect(resolveAccent(null).light).toBe('#1c1c1a')
    expect(resolveAccent('xyz').dark).toBe('#f2f1ee')
  })
  it('normaliza hexadecimal', () => {
    expect(normalizeHex(' #c2410c ')).toBe('#C2410C')
    expect(normalizeHex('12345')).toBeNull()
  })
  it('mantém contraste legível nos dois modos', () => {
    for (const hex of ['#C2410C', '#2563EB', '#FFEB3B', '#000080', '#FFFFFF', '#000000']) {
      const c = resolveAccent(hex)
      expect(contrast(parseInt(c.light.slice(1), 16), 0xffffff)).toBeGreaterThanOrEqual(4.5)
      expect(contrast(parseInt(c.dark.slice(1), 16), 0x161614)).toBeGreaterThanOrEqual(4.5)
    }
  })
})
