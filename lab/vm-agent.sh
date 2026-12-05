#!/bin/bash
# Run this INSIDE the VM's Terminal and leave the window open (scripts/vm.sh copies it into .vm/share):
#   bash "/Volumes/My Shared Files/share/agent.sh"
#
# Runs lab commands that Claude drops into the shared folder (cmd/*.sh) and writes
# the output back (out/). Uses only the shared folder, with no network or passwords.
# Everything runs inside this VM. Press Ctrl-C to stop.
SHARE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$SHARE/cmd" "$SHARE/out"
echo "Dock Lab agent running as $(whoami). Waiting for commands… (Ctrl-C to stop)"
while true; do
  for f in "$SHARE"/cmd/*.sh; do
    [[ -e "$f" ]] || continue
    id="$(basename "$f" .sh)"
    echo "▶ $id"
    ( cd "$SHARE" && bash "$f" ) > "$SHARE/out/$id.log" 2>&1
    echo $? > "$SHARE/out/$id.exit"
    rm -f "$f"
  done
  sleep 0.5
done
