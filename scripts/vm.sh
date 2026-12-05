#!/usr/bin/env bash
# Run commands inside the Dock Lab VM (UTM) through the shared folder.
# Inside the VM, keep agent.sh running in Terminal:
#   bash "/Volumes/My Shared Files/share/agent.sh"
#
#   ./scripts/vm.sh run 'defaults read com.apple.dock'   run a command, print its output
#   ./scripts/vm.sh push <path>                          copy a file/app into the shared folder (VM sees it in "My Shared Files/share/files")
# No network or passwords are involved. The VM only sees .vm/share.
set -euo pipefail
cd "$(dirname "$0")/.."

SHARE=".vm/share"
mkdir -p "$SHARE/cmd" "$SHARE/out" "$SHARE/files"
[[ -f "$SHARE/agent.sh" ]] || cp lab/vm-agent.sh "$SHARE/agent.sh"   # never overwrite: the VM may be running it

case "${1:-}" in
  run)
    shift
    id="c$(date +%s)$RANDOM"
    printf '%s\n' "$*" > "$SHARE/cmd/$id.tmp"
    mv "$SHARE/cmd/$id.tmp" "$SHARE/cmd/$id.sh"   # atomic: the agent never sees half a file
    for _ in $(seq 1 240); do                     # wait up to 2 minutes
      if [[ -f "$SHARE/out/$id.exit" ]]; then
        cat "$SHARE/out/$id.log"
        code=$(cat "$SHARE/out/$id.exit")
        rm -f "$SHARE/out/$id.log" "$SHARE/out/$id.exit"
        exit "$code"
      fi
      sleep 0.5
    done
    rm -f "$SHARE/cmd/$id.sh"
    echo "No answer from the VM. Is agent.sh running in its Terminal?" >&2
    exit 124 ;;
  push)
    rm -rf "$SHARE/files/$(basename "$2")"
    cp -R "$2" "$SHARE/files/"
    echo "Copied to VM: My Shared Files/share/files/$(basename "$2")" ;;
  *)
    echo "Usage: $0 run <cmd> | push <path>" >&2; exit 1 ;;
esac
