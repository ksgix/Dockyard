import type { Register } from 'claude-code'

// Claude Code knows how much of your limits is used after each answer. This writes the two
// percentages and reset times to a file Widgets Window reads. Nothing else is saved or sent.
export const register: Register = on => {
  on('session.measure', async ($, e, next) => {
    const result = await next(e)
    const limits = e.rateLimits
      .filter(l => l.kind === 'five_hour' || l.kind === 'seven_day')
      .map(({ kind, percentUsed, resetsAt }) => ({ kind, percentUsed, resetsAt }))
    const home = await $.env.get('HOME')

    if (e.changed.includes('rateLimits') && limits.length > 0 && home) {
      await $.fs.write(
        `${home}/Library/Application Support/Dockyard/claude-usage.json`,
        JSON.stringify({ limits }),
      )
    }
    return result
  })
}
