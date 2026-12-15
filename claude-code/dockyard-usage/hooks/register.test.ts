import { expect, test } from 'claude-code/testing'

const measured = {
  context: { tokens: 1000, window: 200000, percent: 1 },
  rateLimits: [
    { kind: 'five_hour', percentUsed: 23.5, resetsAt: '2026-12-15T09:50:00.016Z' },
    { kind: 'seven_day', percentUsed: 81, resetsAt: '2026-12-15T18:00:00.016Z' },
    { kind: 'spend_limit', percentUsed: 4 },
  ],
  changed: ['rateLimits'],
} as const

const collect = (on: any) => {
  const files: { path: string; data: string }[] = []
  on('env.get', () => ({ value: '/Users/me' }))
  on('fs.write', (_: unknown, e: any) => {
    files.push({ path: e.path, data: e.data ?? e.text })
    return { value: undefined }
  })
  on('session.measure', (_: unknown, e: any) => ({ changed: e.changed }))
  return files
}

test('saves the two limits and nothing else', async ($, on) => {
  const files = collect(on)
  await $.session.measure(measured as any)
  expect(files.length).toBe(1)
  expect(files[0]!.path).toBe('/Users/me/Library/Application Support/Dockyard/claude-usage.json')
  expect(JSON.parse(files[0]!.data)).toEqual({ limits: measured.rateLimits.slice(0, 2) })
})

test('writes nothing when no limit moved, or there is none', async ($, on) => {
  const files = collect(on)
  await $.session.measure({ ...measured, changed: ['context'] } as any)
  await $.session.measure({ ...measured, rateLimits: [] } as any)
  expect(files.length).toBe(0)
})
