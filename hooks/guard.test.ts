import { expect, test } from 'claude-code/testing'
import { check } from './register'

const ROOT = '/Users/me/.claude/mods/codex-pair'
const SH = `${ROOT}/skills/codex-pair/codex-pair.sh`

const allowed = [
  `${SH} start /tmp/s/pair`,
  `bash "${SH}" resume "/tmp/my dir/pair"`,
  'codex exec --help',
  'codex exec resume --help',
  'codex --version',
  'which codex',
  'ls ~/.codex',
  'echo hi',
  'cat workspace-write.txt',
]

const blocked = [
  'codex exec --sandbox read-only - < m.txt', // direct call, even read-only
  'codex e "hi"',
  '/opt/homebrew/bin/codex exec --sandbox read-only hi',
  '"codex" exec hi',
  'codex -p work exec --sandbox read-only hi',
  'codex exec resume --last hi',
  'codex exec fork 01a2 hi',
  'codex exec --approve-for-me hi',
  'codex exec --trust hi',
  'codex exec hi --help', // help flag next to a real prompt
  `${SH} start /tmp/x; codex exec --yolo hi`, // chained after the launcher
  `${SH} start "$(codex exec hi)"`,
  'grep codex notes.txt', // strict on purpose: any line naming codex is checked
  `${SH} review /tmp/x`, // unsupported mode
  `${SH} start /tmp/x extra`, // extra argument
  `${SH} start /tmp/x && rm -rf /tmp/x`, // chained after the launcher
  `${SH}\nstart\n/tmp/x`, // split over lines: Bash runs three commands
  `${SH} start /tmp/x\ncodex exec hi`,
  'codex exec\n--help',
  'echo x;/usr/local/bin/codex --help', // chained before a path-qualified help call
  'echo x; codex --help',
  '/opt/homebrew/bin/codex --help', // help is allowed bare only
  'codex</dev/null --help', // redirection attached to the word
  'codex>out.txt exec hi',
  'echo hi>codex',
  `/tmp/other/codex-pair.sh start /tmp/x`, // a launcher that isn't this plugin's
]

for (const command of allowed)
  test(`allows: ${command}`, () => {
    expect(check(command, ROOT)).toBeUndefined()
  })

for (const command of blocked)
  test(`blocks: ${command}`, () => {
    expect(check(command, ROOT)).toBeDefined()
  })

test('the hook denies a direct codex call through the engine', async ($, on) => {
  let ran = false
  on('tool.call', { tool: 'Bash' }, () => {
    ran = true
    return { result: { stdout: '', stderr: '', interrupted: false } }
  })
  await $.tool.call({ tool: 'Bash', command: 'codex exec hi' })
  expect(ran).toBe(false)
})
