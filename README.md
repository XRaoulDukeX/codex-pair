# codex-pair

A Claude Code plugin for working with Codex, OpenAI's command-line agent, as a read-only reviewer. Claude leads and Codex reviews and challenges it. Each Codex reply is shown in full, and the two go back and forth until they agree or need you, six rounds at most.

It adds:

- **A `/codex-pair` skill** with the rules for when and how to bring in Codex:
  - **Pre-commit review:** Codex reviews the diff and the intended behavior.
  - **Acceptance review:** Codex checks raw evidence (test output, logs, screenshots) against the request, never Claude's own summary.
  - **Independent diagnosis:** Codex sees the symptoms before Claude's theory.
  - **High-impact decision review:** Codex checks the assumptions behind migrations, deletions and big design choices.

  Rounds stop as soon as there's an answer or a check that will settle the question.
- **A launcher** (`skills/codex-pair/codex-pair.sh`) that always runs Codex read-only, with fixed arguments. It shows a reply only when Codex's event log proves the reply belongs to the current round: one thread, a completed turn, and a final message that matches the reply file. It runs one round at a time per folder, can attach screenshots, and cleans up when it's stopped.
- **A guard** on Claude's Bash commands that refuses any other way of running Codex. It's a guardrail on Claude's own commands, not a security boundary: a deliberately hidden call can get past a text check. The read-only sandbox is the real protection, and MCP servers in your Codex config run outside it.

## Requirements

- Claude Code
- The Codex CLI, installed and signed in (`codex --version`)
- `bash` and `python3` (both come with macOS)

## Install

At the prompt of a Claude Code terminal session:

```
/plugin install codex-pair --marketplace XRaoulDukeX/codex-pair
```

Answer `y` to add the marketplace, then press Enter to pick the user scope.

From a shell:

```bash
claude plugin install codex-pair --marketplace XRaoulDukeX/codex-pair
```

In the Claude desktop app, where `/plugin` doesn't run, click + next to the prompt box, choose Plugins, then Add marketplace with `XRaoulDukeX/codex-pair`, then Add plugin.

## Use

Type `/codex-pair`, or ask Claude for a second opinion from Codex, a Codex review, or to have Codex check its work.

## Tests

```bash
claude plugin test <plugin folder>
```

```bash
bash <plugin folder>/tests/launcher.sh
```

The first command runs the guard tests. The second runs the launcher against a fake Codex, so no model is called.
