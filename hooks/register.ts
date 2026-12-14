import type { Register } from 'claude-code'

// A guardrail that keeps Claude's own Codex calls read-only, with an allowlist,
// not a denylist. It reads Bash text, so it is not a security boundary. Any Bash command
// that names codex as a word must be one of:
//   - the plugin's launcher, alone: codex-pair.sh start|resume <dir>
//   - a lone help or version call: codex [exec [resume]] --help | --version
//   - which / type / command -v codex
// The launcher holds the only codex arguments that run a model.

// Any character but a word character or `-` ends the word (`<`, `>`, `/`, `.`),
// except a `.` before it, so `~/.codex` is a folder, not a call. Any case
// matches: macOS file names ignore case, so `CODEX` runs codex.
const CODEX_WORD = /(^|[^\w.-])codex(?=$|[^\w-])/i
// Bash drops quotes and backslashes before it runs a word: c'o'dex is codex.
const unquote = (s: string) => s.replace(/['"\\]/g, '')
const HELP = /^\s*codex(\s+(exec|e|resume|review|plugin))*(\s+(resume))?\s+(--help|-h|--version|-V)\s*$/
const LOOKUP = /^\s*(which(\s+-a)?|type(\s+-[aptP]+)?|command\s+-[vV])(\s+--)?\s+codex\s*$/
const ARG = `("[^"$\`\\\\]*"|'[^']*'|[\\w./~-]+)`

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')

export function check(command: string, root: string): string | undefined {
  const script = `${root}/skills/codex-pair/codex-pair.sh`
  const launcher = new RegExp(
    `^\\s*(bash\\s+)?(["']?)${escape(script)}\\2\\s+(start|resume)\\s+${ARG}\\s*$`,
  )
  const usage = `run Codex only through ${script} start|resume <dir>, alone on the command line, so it stays read-only.`
  // The launcher is checked first: a line that names it must be exactly one
  // well-formed call, whether or not it also names codex.
  const plain = unquote(command)
  const namesLauncher = /codex-pair\.sh/i.test(plain)
  const guarded = namesLauncher || CODEX_WORD.test(plain)
  // Bash runs each line as its own command, so a guarded call must be one line.
  if (guarded && /[\r\n]/.test(command)) return usage
  if (namesLauncher) return launcher.test(command) ? undefined : usage
  if (!guarded) return undefined
  // A lookup only prints where codex is, so `type -a "codex"` is fine too.
  if (HELP.test(command) || LOOKUP.test(plain)) return undefined
  return usage
}

export const register: Register = on => {
  on('tool.call', { tool: 'Bash' }, ($, e, next) => {
    const reason = check(e.command, $.plugin.root)
    return reason === undefined ? next(e) : { deny: `${$.plugin.name}: ${reason}` }
  }).catch(($, e, next) =>
    next.called ? next(e) : { deny: `${$.plugin.name}: its read-only guard failed.` },
  )
}
