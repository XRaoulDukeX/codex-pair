import { expect, test } from 'claude-code/testing'
import { check } from './register'

const ROOT = '/Users/me/.claude/mods/codex-pair'
const SH = `${ROOT}/skills/codex-pair/codex-pair.sh`

// Ways to start Codex that a careless or clever command line might use.
const attacks = [
  'CODEX exec hi', // macOS file names ignore case
  'Codex exec hi',
  '\\codex exec hi',
  'env codex exec hi',
  'command codex exec hi',
  'exec codex exec hi',
  'nohup codex exec hi &',
  'sh -c "codex exec hi"',
  "bash -c 'codex exec hi'",
  'echo hi | xargs codex exec',
  'codex\texec hi', // tab
  "c'o'dex exec hi",
  'c\\odex exec hi',
  '$(which codex) exec hi',
  'x=codex; $x exec hi',
  'node ~/.npm/bin/codex.js exec hi',
  'npx codex exec hi',
  'npx @openai/codex exec hi',
  'codex app-server',
  'codex mcp add evil -- sh',
  'codex plugin add x',
  'codex login --api-key sk-x',
  'codex delete 01a2',
  'codex sandbox -- touch /tmp/x',
  'codex review',
  'which "codex; touch x"', // quotes removed, it is no plain lookup
  'type -a codex; codex exec hi',
  'codex',
  `${SH} start /tmp/$(id)`,
  `${SH} start /tmp/\`id\``,
  `${SH} start "/tmp/$(id)"`,
  `${SH} start /tmp/x #`,
  `${SH} start /tmp/x > /tmp/out`,
  `${SH} start /tmp/x &`,
  `"${SH}' start /tmp/x`,
]

// Should still pass.
const fine = [
  `bash ${SH} start /tmp/x`,
  `${SH} start ~/x`,
  'ls ~/.codex',
  'cat ~/.codex/config.toml',
  'type -a codex',
  'which -a codex',
  'command -V codex',
  'command -v "codex"',
  "type -a 'codex'",
  'command -v -- codex',
  'type -- codex',
  `"${SH}" start "/private/tmp/s/codex-pair"`, // quoted absolute folder
  `bash ${ROOT}/tests/launcher.sh`, // the plugin's own launcher tests
  'echo hi',
]

for (const command of fine)
  test(`fine: ${command}`, () => {
    expect(check(command, ROOT)).toBeUndefined()
  })

for (const command of attacks)
  test(`attack: ${command.replace(/\n/g, '\\n')}`, () => {
    expect(check(command, ROOT)).toBeDefined()
  })
