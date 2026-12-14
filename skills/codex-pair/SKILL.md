---
name: codex-pair
description: Work with Codex (OpenAI's CLI agent) as a read-only reviewer. Claude leads and Codex reviews and challenges it over `codex exec`. Use it when the user asks to bring in Codex, get a second opinion from Codex, or have Codex review or check work, or when they type /codex-pair. Covers the 4 agreed uses, the evidence rule, the stop rule and the exact commands.
---

# Working with Codex

Claude leads. Codex reviews and challenges Claude from the terminal and stays read-only. Talk to Codex directly, like a colleague, without hedging.

## When to bring in Codex: the 4 uses

Claude and Codex agreed on these uses:

1. **Pre-commit review.** Send Codex the diff and the intended behavior. It flags concrete regressions and suggests checks.
2. **Acceptance review.** Send Codex the user's request, the result and the raw evidence that it works: test output, command logs, screenshots or page text. Never send just your own description of the result, because that is the part you are biased about. Codex checks whether the evidence shows the request was met.
3. **Independent diagnosis.** Send Codex the symptoms and the raw evidence *before* your own theory. It names the check that best tells the leading explanations apart. Then compare its theory with yours.
4. **High-impact decision review.** Use this for migrations, deletions and consequential design choices. Send Codex the plan and its assumptions. It checks them against the files and flags what has to be verified live.

Don't hold open-ended design debates: they end in talk, not in a check that decides the question.

## How a session runs

- Show each Codex reply in full under **Codex:** and each of your own messages under **Claude:**.
- **Stop rule:** stop as soon as you have an answer or a check that will settle the question. Six rounds is a ceiling, not a target. Then give the user a short summary: what you agreed on, what is still open, and what needs them.
- Codex stays read-only. Run it only through the launcher (see Commands). The plugin's guard refuses other recognizable ways of running it, but the guard is a guardrail on Claude's own commands, not a security boundary.
- Making the pairing folder and writing or reading the files in it is part of the job, so don't ask about that. Ask the user before running any other command, and before installing or changing anything, Codex's own config and plugins included.
- Never send Codex passwords, keys, tokens, account numbers or personal data. Check every file you attach.

## Commands

Codex runs only through the launcher next to this file, `codex-pair.sh`, in this skill's base directory. The plugin's guard refuses any other Bash line that names codex, in any case. The exceptions are a lone `codex ... --help` or `--version`, and `which`, `type` or `command -v codex`. The launcher's arguments are fixed: read-only sandbox, high reasoning effort, `--json`, no `--last`, no `fork`, no `-p` profile and no `--trust`.

Once per session, check that the CLI still accepts those arguments: run `codex exec --help` and `codex exec resume --help`, each on its own line. If it doesn't, tell the user the launcher needs updating. Don't work around it.

1. Make a new folder for each pairing in the session's scratchpad. Write its absolute path out in full. The guard refuses `$VARIABLES` on a launcher line, and Bash leaves a quoted `~` as a literal `~`, which becomes a wrong relative folder.
2. Write your message to `<dir>/msg.txt` with the Write tool, not with Bash. The guard refuses any Bash line that names codex, including a heredoc. Edit this plugin's own files with Edit or Write for the same reason. The message goes to Codex on stdin, so its text never reaches the command line.
3. If Codex should look at a project, write the project's absolute path, on one line, to `<dir>/project` before `start`. Every round then uses that folder as Codex's working root. Without it, Codex starts wherever your shell is, so name files by their absolute path in your message.
4. To show Codex a screenshot, put the picture (png, jpg, gif or webp) in `<dir>/images/` before the round. The launcher attaches it to that round only and then moves it to `images-sent-<round>/`. If the round fails, it puts the picture back. Avoid commas in picture paths: Codex splits on them, so the launcher refuses them. Codex can't run the app, so screenshots, logs and test output are how it sees evidence.
5. Run `bash <base dir>/codex-pair.sh start <dir>` for the first round and `bash <base dir>/codex-pair.sh resume <dir>` after that. Keep the `bash`: an install may not keep the script executable. Run each alone on the command line, with a timeout of about 5 minutes. `start` needs a folder with no `thread_id` yet, and it saves the new id only after the round succeeds. `resume` continues only that thread. The launcher refuses links, blank messages, and a `thread_id` that isn't a single id on one line. It runs one round at a time per folder. If a killed round left `<dir>/.round-lock` behind, remove that folder only once you're sure no round is running. To stop a round, send the launcher TERM; a background launcher ignores INT. Stopping the launcher stops Codex too, puts the round's pictures back and warns that Codex may already have seen them. Each round sends its own copy of the message, `msg-<round>.txt`.
6. The launcher shows a reply only when Codex's event stream proves it belongs to this round: one thread, the expected one, a completed turn, and a final message that matches the reply file. Otherwise it exits non-zero and prints the reason and Codex's error output, and you tell the user the round failed. Never show an older reply in its place.

Known limits:
- `--sandbox read-only` covers the shell commands Codex runs. MCP servers in the user's Codex config run outside that sandbox. Don't change that config without asking the user.
- The launcher needs `python3` to check replies.

To test the plugin itself, run `claude plugin test <plugin folder>` for the guard and `bash <plugin folder>/tests/launcher.sh` for the launcher, which runs against a fake codex.

## Codex's reasoning

The launcher asks for detailed reasoning summaries and prints any it gets, along with the reasoning tokens used so far in the thread. Summaries are often short headings, or missing. When they are, report the token count and never make up Codex's reasoning. Give your own reasoning in a line or two under each **Claude:** message.
