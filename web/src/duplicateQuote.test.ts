import { describe, expect, it } from 'vitest'
import { calculate, defaultJob, defaultSettings, type PrintJob } from './core/calculator'
import { isDuplicateQuote } from './core/models'

const quote = (patch: Partial<PrintJob> = {}, settings = defaultSettings) => {
  const job = { ...defaultJob, name: 'Vaso', partWeight: 100, ...patch }
  return { job, settings, result: calculate(settings, job) }
}

describe('isDuplicateQuote', () => {
  it('mesmo nome, preço e parâmetros é duplicata (nome sem diferenciar caixa/espaços)', () => {
    expect(isDuplicateQuote(quote(), quote({ name: '  vaso ' }))).toBe(true)
  })
  it('nome, parâmetros da peça ou fixos diferentes não são duplicata', () => {
    expect(isDuplicateQuote(quote(), quote({ name: 'Copo' }))).toBe(false)
    expect(isDuplicateQuote(quote(), quote({ partWeight: 250 }))).toBe(false)
    expect(isDuplicateQuote(quote(), quote({}, { ...defaultSettings, spoolPrice: defaultSettings.spoolPrice + 10 }))).toBe(false)
  })
})
