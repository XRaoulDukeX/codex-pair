#!/bin/bash
# Tests the launcher against a fake codex. Run: bash <plugin>/tests/launcher.sh
H=$(cd "$(dirname "$0")" && pwd)
L="$H/../skills/codex-pair/codex-pair.sh"
chmod +x "$H/fakebin/"* "$L"
export PATH="$H/fakebin:$PATH"
W=$(mktemp -d "${TMPDIR:-/tmp}/pair-test.XXXXXX") && [[ -d "$W" ]] || { echo "could not make a scratch folder" >&2; exit 1; }
trap 'rm -rf "$W"' EXIT
pass=0; failn=0
expect() { # name wanted_exit got_exit [ok|bad]
  if [[ "$2" == "$3" && "${4:-ok}" == ok ]]; then pass=$((pass+1)); echo "PASS $1";
  else failn=$((failn+1)); echo "FAIL $1 (wanted exit $2, got $3, check ${4:-ok})"; echo "$out" | sed 's/^/    | /'; fi
}
new() { d="$W/$1"; mkdir -p "$d"; echo "hello" > "$d/msg.txt"; echo "$d"; }
shows() { [[ "$out" == *"$1"* ]] && echo ok || echo bad; }
hides() { [[ "$out" != *"$1"* ]] && echo ok || echo bad; }

d=$(new a)
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?
c=$(shows "reply from fake (ok)"); [[ -f "$d/thread_id" ]] || c=bad
expect "start ok saves thread and prints reply" 0 $rc $c
c=$(shows $'**Plan** with "quotes"\nline two'); expect "reasoning summary decoded" 0 0 $c
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; expect "second start in same folder refused" 2 $rc
out=$(FAKE_MODE=ok "$L" resume "$d" 2>&1); rc=$?; expect "resume ok" 0 $rc $(shows "reply from fake (ok)")
out=$(FAKE_MODE=wrongthread "$L" resume "$d" 2>&1); rc=$?; expect "different thread: no reply" 1 $rc $(hides "reply from fake")
out=$(FAKE_MODE=twothreads "$L" resume "$d" 2>&1); rc=$?; expect "two thread ids: no reply" 1 $rc $(hides "reply from fake")
out=$(FAKE_MODE=stale "$L" resume "$d" 2>&1); rc=$?; expect "reply file differs from stream: no reply" 1 $rc $(hides "Previous reply")
out=$(FAKE_MODE=noagent "$L" resume "$d" 2>&1); rc=$?; expect "no agent message: no reply" 1 $rc
out=$(FAKE_MODE=turnfailed "$L" resume "$d" 2>&1); rc=$?; expect "failed turn: no reply" 1 $rc $(hides "reply from fake")
out=$(FAKE_MODE=notjson "$L" resume "$d" 2>&1); rc=$?; expect "garbage stream: no reply" 1 $rc
out=$(FAKE_MODE=fail "$L" resume "$d" 2>&1); rc=$?; expect "failed resume shows stderr, no reply" 1 $rc $(shows boom)
out=$(FAKE_MODE=dashn "$L" resume "$d" 2>&1); rc=$?; expect "summary '-n' is printed" 0 $rc $(shows $'summaries ---\n-n\n')

d=$(new b)
out=$(FAKE_MODE=fail "$L" start "$d" 2>&1); rc=$?
c=ok; [[ -e "$d/thread_id" ]] && c=bad; expect "failed start saves no thread" 1 $rc $c
for m in nojson noturn emptyreply; do
  d=$(new "c-$m"); out=$(FAKE_MODE=$m "$L" start "$d" 2>&1); rc=$?
  c=$(hides "reply from fake"); [[ -e "$d/thread_id" ]] && c=bad
  expect "start with $m fails cleanly" 1 $rc $c
done

d=$(new empty); printf '  \n' > "$d/msg.txt"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; expect "blank message refused" 2 $rc
d=$(new "with space"); out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; expect "folder with a space" 0 $rc
new rel > /dev/null; out=$(cd "$W" && FAKE_MODE=ok "$L" start rel 2>&1); rc=$?; expect "relative folder" 0 $rc

d=$(new crlf); printf '11111111-2222-3333-4444-555555555555\r\n' > "$d/thread_id"
out=$(FAKE_MODE=ok "$L" resume "$d" 2>&1); rc=$?; expect "thread_id with CRLF resumes" 0 $rc
d=$(new split); printf 'aaaa\naaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa\n' > "$d/thread_id"
out=$(FAKE_MODE=ok "$L" resume "$d" 2>&1); rc=$?; expect "thread_id split over lines refused" 2 $rc
d=$(new linkid); printf '11111111-2222-3333-4444-555555555555\n' > "$W/id.txt"; ln -s "$W/id.txt" "$d/thread_id"
out=$(FAKE_MODE=ok "$L" resume "$d" 2>&1); rc=$?; expect "linked thread_id refused" 2 $rc
d=$(new linkmsg); rm "$d/msg.txt"; echo hi > "$W/elsewhere.txt"; ln -s "$W/elsewhere.txt" "$d/msg.txt"
out=$("$L" start "$d" 2>&1); rc=$?; expect "linked msg.txt refused" 2 $rc

d=$(new race)
(FAKE_MODE=sleep "$L" start "$d" > "$W/r1" 2>&1; echo $? > "$W/r1.rc") &
(FAKE_MODE=sleep "$L" start "$d" > "$W/r2" 2>&1; echo $? > "$W/r2.rc") &
wait
rcs="$(cat "$W/r1.rc") $(cat "$W/r2.rc")"
c=bad; [[ "$rcs" == "0 "[12] || "$rcs" == [12]" 0" ]] && c=ok
expect "two racing starts: exactly one wins ($rcs)" 0 0 $c

d=$(new argv); mkdir "$d/proj"; echo "$d/proj" > "$d/project"; mkdir "$d/images"; echo x > "$d/images/shot.png"
FAKE_LOG="$d/argv.log" FAKE_MODE=ok "$L" start "$d" > /dev/null 2>&1
FAKE_LOG="$d/argv.log" FAKE_MODE=ok "$L" resume "$d" > /dev/null 2>&1
s=$(sed -n 1p "$d/argv.log"); r=$(sed -n 2p "$d/argv.log")
c=bad; [[ "$s" == *"--sandbox read-only --cd $d/proj"* && "$s" == *"--image=$d/images-sending-"*"/shot.png -" ]] && c=ok
expect "start: read-only, project folder, picture attached" 0 0 $c
c=bad; [[ "$r" == *"--sandbox read-only --cd $d/proj"*" resume 1111"* && "$r" != *"--image"* ]] && c=ok
expect "resume: read-only, same project folder, picture not sent twice" 0 0 $c
c=bad; ls "$d"/images-sent-*/shot.png > /dev/null 2>&1 && c=ok; expect "sent picture moved aside" 0 0 $c

d=$(new badproj); echo "relative/path" > "$d/project"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; expect "relative project path refused" 2 $rc
d=$(new badimg); mkdir "$d/images"; echo x > "$d/images/notes.txt"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; expect "non-picture in images refused" 2 $rc

d=$(new rec)
out=$(FAKE_MODE=recovered "$L" start "$d" 2>&1); rc=$?
expect "recovered error: reply shown with a notice" 0 $rc $(shows "Reconnecting")
d=$(new comm)
out=$(FAKE_MODE=commentary "$L" start "$d" 2>&1); rc=$?
expect "progress note only: no reply" 1 $rc $(hides "inspect the diff")
d=$(new comma); mkdir "$d/images"; echo x > "$d/images/Chart, December.png"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; expect "comma in a picture path refused" 2 $rc
d=$(new midround); mkdir "$d/images"; echo x > "$d/images/first.png"
FAKE_LOG="$d/argv.log" FAKE_ADD="$d/images/added.png" FAKE_MODE=ok "$L" start "$d" > /dev/null 2>&1
c=bad; [[ -f "$d/images/added.png" && $(ls "$d"/images-sent-*/) == first.png ]] && ! grep -q added.png "$d/argv.log" && c=ok
expect "picture added mid-round waits for the next round" 0 0 $c
d=$(new giveback); mkdir "$d/images"; echo x > "$d/images/shot.png"
out=$(FAKE_MODE=fail "$L" start "$d" 2>&1); rc=$?
c=bad; [[ -f "$d/images/shot.png" ]] && ! ls -d "$d"/images-sending-* > /dev/null 2>&1 && c=ok
expect "failed round puts the picture back" 1 $rc $c

d=$(new analysis); out=$(FAKE_MODE=analysis "$L" start "$d" 2>&1); rc=$?
expect "phased non-final message: no reply" 1 $rc $(hides "inspect the diff")
d=$(new crlfreply); out=$(FAKE_MODE=crlf "$L" start "$d" 2>&1); rc=$?
expect "reply with CRLF inside matches" 0 $rc $(shows "Line 2")

d=$(new noclobber); mkdir "$d/images"; echo old > "$d/images/shot.png"
out=$(FAKE_ADD="$d/images/shot.png" FAKE_MODE=fail "$L" start "$d" 2>&1); rc=$?
c=bad; [[ $(cat "$d/images/shot.png") == x && $(cat "$d"/images-sending-*/shot.png) == old ]] && c=ok
expect "rollback keeps the newer picture and the older one" 1 $rc $c

d=$(new lock); echo 11111111-2222-3333-4444-555555555555 > "$d/thread_id"
(FAKE_MODE=sleep "$L" resume "$d" > /dev/null 2>&1; echo $? > "$W/l1.rc") &
sleep 0.5
out=$(FAKE_MODE=ok "$L" resume "$d" 2>&1); rc=$?
wait
c=$(shows "another round is running"); [[ $(cat "$W/l1.rc") == 0 && ! -e "$d/.round-lock" ]] || c=bad
expect "a second round in the same folder waits its turn" 2 $rc $c

d=$(new stop); mkdir "$d/images"; echo x > "$d/images/shot.png"
FAKE_MODE=sleep "$L" start "$d" > "$W/stop.out" 2>&1 &
p=$!; sleep 0.5; kill -TERM $p; wait $p; rc=$?
c=bad; [[ -f "$d/images/shot.png" && ! -e "$d/.round-lock" ]] && ! ls -d "$d"/images-sending-* > /dev/null 2>&1 && c=ok
expect "stopped round puts the picture back and frees the folder" 130 $rc $c

d=$(new leftover); mkdir "$d/images-sending-old"; echo x > "$d/images-sending-old/a.png"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?
expect "leftover batch from an interrupted round is reported" 0 $rc $(shows "interrupted round left pictures")

d=$(new snapshot); echo "Review the patch." > "$d/msg.txt"
FAKE_STDIN="$d/sent.txt" FAKE_MODE=ok "$L" start "$d" > /dev/null 2>&1
c=bad; [[ $(cat "$d/sent.txt") == "Review the patch." && $(cat "$d"/msg-*.txt) == "Review the patch." ]] && c=ok
expect "the round sends its own copy of the message" 0 0 $c

d=$(new hang)
FAKE_MODE=hang "$L" start "$d" > "$W/hang.out" 2>&1 &
p=$!; sleep 0.5; t0=$SECONDS; kill -TERM $p; wait $p; rc=$?; took=$((SECONDS - t0))
c=bad; [[ $took -le 3 && ! -e "$d/.round-lock" ]] && ! pgrep -f "sleep 30" > /dev/null && c=ok
expect "TERM stops Codex too and frees the folder at once (${took}s)" 130 $rc $c

d=$(new sentleft); mkdir "$d/images-sending-old"; echo x > "$d/images-sending-old/a.png"; : > "$d/images-sending-old/.sent"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?
c=$(shows "already got"); [[ "$out" == *"to send them again"* ]] && c=bad
expect "an unarchived sent batch is not offered for resending" 0 $rc $c

d=$(new badutf); out=$(FAKE_MODE=badutf "$L" start "$d" 2>&1); rc=$?
expect "invalid UTF-8 in the reply file: no reply" 1 $rc $(shows "not valid UTF-8")

d=$(new readonly); chmod 555 "$d"
out=$(FAKE_MODE=ok "$L" start "$d" 2>&1); rc=$?; chmod 755 "$d"
c=$(shows "could not lock"); [[ "$out" == *"another round"* ]] && c=bad
expect "an unwritable folder is reported as such" 2 $rc $c

d=$(new spawner)
FAKE_MODE=spawner "$L" start "$d" > /dev/null 2>&1 &
p=$!; sleep 0.5; kill -TERM $p; wait $p; rc=$?; sleep 0.3
c=bad; ! pgrep -f "sleep 31" > /dev/null && [[ ! -e "$d/.round-lock" ]] && c=ok
expect "TERM also stops what Codex started" 130 $rc $c

d=$(new stubborn)
FAKE_MODE=stubborn "$L" start "$d" > /dev/null 2>&1 &
p=$!; sleep 0.5; t0=$SECONDS; kill -TERM $p; wait $p; rc=$?; took=$((SECONDS - t0))
c=bad; [[ $took -le 7 && ! -e "$d/.round-lock" ]] && ! pgrep -f "fakebin/codex" > /dev/null && c=ok
expect "a Codex that ignores TERM is killed after the grace period (${took}s)" 130 $rc $c

d=$(new nul); printf '1111\0001111-2222-3333-4444-555555555555\n' > "$d/thread_id"
out=$(FAKE_MODE=ok "$L" resume "$d" 2>&1); rc=$?; expect "a NUL byte in thread_id is refused" 2 $rc

d=$(new pending)
FAKE_MODE=ok "$L" start "$d" > /dev/null 2>&1 & p=$!; kill -TERM $p; wait $p
c=bad; [[ ! -e "$d/.round-lock" ]] && c=ok
expect "TERM at any moment leaves no lock behind" 0 0 $c

echo "== $pass passed, $failn failed"
[[ $failn -eq 0 ]]
