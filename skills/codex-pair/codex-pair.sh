#!/bin/bash
# codex-pair.sh start|resume <dir>
# Sends <dir>/msg.txt to Codex, read-only, with fixed arguments.
#   start:  needs a dir with no thread_id yet; saves the new thread's id only
#           after the round succeeds
#   resume: continues the thread in <dir>/thread_id (never --last, never fork)
# Optional, written by Claude before a round:
#   <dir>/project  one absolute path: Codex's working folder (--cd), every round
#   <dir>/images/  pictures attached to this round only, then moved to
#                  <dir>/images-sent-<round>/
# A round's reply is shown only when the event stream proves it: one thread,
# the expected one, a completed turn, and a final agent message that matches
# the reply file Codex wrote for this round.
set -uo pipefail
set -o noclobber

UUID='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
fail() { echo "codex-pair: $*" >&2; exit 2; }
plain_file() { [[ -f "$1" && ! -L "$1" ]]; }

[[ $# -eq 2 ]] || fail "usage: codex-pair.sh start|resume <dir holding msg.txt>"
cmd=$1
dir=$2
[[ "$cmd" == start || "$cmd" == resume ]] || fail "mode must be start or resume"
[[ -d "$dir" && ! -L "$dir" ]] || fail "$dir is not a plain folder"

# One round at a time per folder. mkdir is atomic; the lock goes on any exit.
# Until the traps are in place a signal is only noted, then acted on, so no
# signal can land between taking the lock and being able to give it back.
lock="$dir/.round-lock"
owned=0
pending=""
trap 'pending=1' INT TERM HUP
round="$(date +%Y%m%d-%H%M%S)-$$"
batch=""        # this round's claimed pictures, set once claimed
child=""        # the running codex process (leader of its own process group)
succeeded=0
unclaim() { # put claimed pictures back, never over a newer file of the same name
  [[ -n "$batch" && -d "$batch" ]] || return 0
  mkdir -p "$dir/images"
  for f in "$batch"/*; do [[ -e "$f" ]] && mv -n "$f" "$dir/images/"; done
  rmdir "$batch" 2>/dev/null \
    || echo "codex-pair: pictures with the same name as newer ones stay in $batch" >&2
}
cleanup() {
  [[ $owned -eq 1 ]] || return 0
  [[ $succeeded -eq 1 ]] || unclaim
  rmdir "$lock" 2>/dev/null
}
stopped() { # stop Codex and anything it started, then let the EXIT trap clean up
  if [[ -n "$child" ]]; then
    kill -TERM -- "-$child" 2>/dev/null || kill -TERM "$child" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
      kill -0 -- "-$child" 2>/dev/null || break
      sleep 0.25
    done
    kill -KILL -- "-$child" 2>/dev/null   # whatever ignored TERM for 5 seconds
    wait "$child" 2>/dev/null
  fi
  echo "codex-pair: stopped; Codex may already have seen this round" >&2
  exit 130
}
trap cleanup EXIT
if ! why=$(mkdir "$lock" 2>&1); then
  [[ -e "$lock" ]] && fail "another round is running in $dir (if none is, a killed one left $lock: remove it)"
  fail "could not lock $dir: $why"
fi
owned=1
# A background job of a non-interactive shell ignores INT: stop it with TERM.
trap stopped INT TERM HUP
[[ -z "$pending" ]] || stopped
for left in "$dir"/images-sending-*; do
  [[ -e "$left" ]] || continue
  if [[ -e "$left/.sent" || -e "$dir/delivered-${left##*/images-sending-}" ]]; then
    echo "codex-pair: $left holds pictures Codex already got; they were not archived. Don't send them again." >&2
  else
    echo "codex-pair: an interrupted round left pictures in $left; Codex may have seen them. Move them into images/ to send them again." >&2
  fi
done

plain_file "$dir/msg.txt" || fail "$dir/msg.txt is missing or a link"
# The round checks and sends its own copy, so a later write to msg.txt can't
# change what this round sends.
msg="$dir/msg-$round.txt"
cp "$dir/msg.txt" "$msg" || fail "could not copy the message for this round"
grep -q '[^[:space:]]' "$msg" || fail "$dir/msg.txt is empty"
command -v python3 > /dev/null 2>&1 || fail "python3 is needed to check Codex's replies"

# One UUID, with at most one line ending (LF or CRLF), in a plain file.
read_thread() {
  plain_file "$1" || return 1
  [[ $(wc -l < "$1") -le 1 ]] || return 1
  # Raw bytes first: $(< file) drops NUL bytes, which would "repair" a bad id.
  [[ $(LC_ALL=C tr -d '0-9a-fA-F\r\n-' < "$1" | wc -c) -eq 0 ]] || return 1
  local id
  id=$(< "$1")
  id=${id%$'\r'}
  [[ "$id" =~ $UUID ]] || return 1
  printf '%s' "$id"
}

cd_args=()
if [[ -e "$dir/project" ]]; then
  plain_file "$dir/project" && [[ $(wc -l < "$dir/project") -le 1 ]] || fail "$dir/project must be a plain file with one path"
  project=$(< "$dir/project"); project=${project%$'\r'}
  [[ "$project" == /* && -d "$project" ]] || fail "$dir/project must hold an absolute path to a folder"
  cd_args=(--cd "$project")
fi

if [[ "$cmd" == start ]]; then
  [[ ! -e "$dir/thread_id" ]] || fail "$dir already has a thread; use resume, or a new folder"
  expected=""
else
  expected=$(read_thread "$dir/thread_id") || fail "$dir/thread_id must be a plain file holding one thread id; run start first"
fi

# Pictures: checked first, then claimed into this round's own batch folder, so
# a picture added mid-round waits for the next round, and a sent one is never
# sent twice. Codex splits --image values at commas, so a comma is refused.
pictures=()
if [[ -d "$dir/images" && ! -L "$dir/images" ]]; then
  for f in "$dir/images"/*; do
    [[ -e "$f" ]] || continue
    plain_file "$f" || fail "$f is not a plain file"
    case "${f##*.}" in png|PNG|jpg|JPG|jpeg|JPEG|gif|GIF|webp|WEBP) ;; *) fail "$f is not a picture";; esac
    [[ "$f" != *,* ]] || fail "$f has a comma in its path, which Codex would split; rename it"
    pictures+=("$f")
  done
fi

events="$dir/events-$round.jsonl"
reply="$dir/reply-$round.txt"
errors="$dir/stderr-$round.txt"
[[ ! -e "$reply" ]] || fail "$reply already exists"
: > "$events" && : > "$errors" || fail "could not create this round's files"

images=()
if [[ -n "${pictures[*]+x}" ]]; then
  mkdir "$dir/images-sending-$round" || fail "could not claim this round's pictures"
  batch="$dir/images-sending-$round"
  for f in "${pictures[@]}"; do
    mv "$f" "$batch/" || fail "could not claim $f"
    images+=("--image=$batch/${f##*/}")
  done
fi

args=(-c model_reasoning_effort="high" -c model_reasoning_summary="detailed"
      exec --skip-git-repo-check --sandbox read-only ${cd_args[@]+"${cd_args[@]}"} --json -o "$reply")
# bash 3.2 (macOS) calls an empty array unbound under set -u, hence ${a[@]+"${a[@]}"}

# Codex runs as a child the launcher waits on, so a signal to the launcher
# reaches the trap at once, and the trap stops Codex before freeing the folder.
# Job control (set -m) puts Codex in its own process group, so the trap can
# stop whatever Codex itself started too.
set -m
if [[ "$cmd" == start ]]; then
  codex "${args[@]}" ${images[@]+"${images[@]}"} - < "$msg" >> "$events" 2>> "$errors" &
else
  codex "${args[@]}" resume ${images[@]+"${images[@]}"} "$expected" - < "$msg" >> "$events" 2>> "$errors" &
fi
child=$!
set +m
wait "$child"
status=$?
child=""

# Checks the stream and prints the report; exit 1 when the round can't be trusted.
report=$(python3 -I - "$events" "$reply" "$expected" "$status" <<'PY'
import json, re, sys
events, reply_path, expected, status = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
def bad(why):
    print(why); sys.exit(1)
threads, summaries, finals, messages, notices = [], [], [], [], []
completed, failed, tokens = False, False, None
def read_strict(path, what):
    # strict UTF-8: a bad byte must not pass as a U+FFFD the event really has
    try: return open(path, encoding="utf-8", newline="").read()
    except UnicodeDecodeError: bad(f"{what} is not valid UTF-8")
    except OSError: bad(f"Codex wrote no {what} this round")
for n, line in enumerate(read_strict(events, "event stream").split("\n"), 1):
    if not line.strip(): continue
    try: e = json.loads(line)
    except ValueError: bad(f"line {n} of the event stream is not JSON")
    t = e.get("type")
    if t == "thread.started": threads.append(e.get("thread_id"))
    elif t == "turn.completed":
        completed = True
        tokens = (e.get("usage") or {}).get("reasoning_output_tokens", tokens)
    elif t == "turn.failed": failed = True
    # An `error` mid-turn can be one Codex recovered from (a reconnect); the
    # exit status, turn.completed and the matching reply decide the round.
    elif t == "error": notices.append(str(e.get("message") or e))
    elif t == "item.completed":
        item = e.get("item") or {}
        if item.get("type") == "reasoning" and item.get("text"): summaries.append(item["text"])
        if item.get("type") == "agent_message":
            phase = item.get("phase")
            if phase == "final_answer": finals.append(item.get("text") or "")
            elif phase is None: messages.append(item.get("text") or "")  # older, unphased
if status != 0: bad(f"Codex exited {status}")
if failed: bad("Codex reported a failed turn")
if not completed: bad("the turn never completed")
ids = set(threads)
if len(ids) != 1: bad(f"expected one thread in the stream, saw {sorted(map(str, ids))}")
thread = threads[0]
if not re.fullmatch(r"[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}", str(thread)): bad("the thread id is not a UUID")
if expected and thread != expected: bad(f"Codex answered on thread {thread}, not {expected}")
final = (finals or messages or [None])[-1]
if not final or not final.strip(): bad("no final message from Codex in this round")
written = read_strict(reply_path, "reply file")
if written.strip() != final.strip(): bad("the reply file does not match this round's final message")
print(thread)
print(f"thread: {thread}")
print(f"reasoning tokens (thread total): {tokens if tokens is not None else 'unknown'}")
if notices: print("--- Codex recovered from ---\n" + "\n".join(notices))
print("--- reasoning summaries ---")
print("\n".join(summaries) if summaries else "(none returned)")
print("--- reply ---")
print(final.rstrip("\n"))
PY
)
if [[ $? -ne 0 ]]; then
  echo "codex-pair: the round failed: $report; no reply shown." >&2
  tail -20 "$errors" >&2
  exit 1
fi

thread=${report%%$'\n'*}
if [[ "$cmd" == start ]]; then
  printf '%s\n' "$thread" > "$dir/thread_id" || { echo "codex-pair: could not save thread $thread; no reply shown." >&2; exit 1; }
fi
succeeded=1
if [[ -n "$batch" && -d "$batch" ]]; then
  # Sent already: mark it first, so a batch that can't be renamed is never
  # mistaken for an interrupted one and sent again.
  : > "$batch/.sent" 2>/dev/null || : > "$dir/delivered-$round" 2>/dev/null \
    || echo "codex-pair: could not record that the pictures in $batch were sent. Don't send them again." >&2
  mv "$batch" "$dir/images-sent-$round" 2>/dev/null \
    || echo "codex-pair: the sent pictures stay in $batch (could not rename it)" >&2
fi
printf '%s\n' "${report#*$'\n'}"
