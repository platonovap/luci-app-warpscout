#!/bin/sh
set -u

JOB_DIR="${1:-}"
JOB_TYPE="${2:-scan}"
if [ -z "$JOB_DIR" ] || [ ! -d "$JOB_DIR" ]; then
	exit 1
fi

PID_FILE="$JOB_DIR/pid"
[ -f "$PID_FILE" ] || exit 0
TARGET_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
[ -n "$TARGET_PID" ] || exit 0

is_warpscout_pid() {
	iwp_pid="$1"
	kill -0 "$iwp_pid" 2>/dev/null || return 1
	if [ -r "/proc/$iwp_pid/cmdline" ]; then
		if tr '\0' ' ' <"/proc/$iwp_pid/cmdline" 2>/dev/null | grep -q "warpscout"; then
			return 0
		fi
		return 1
	fi
	return 0
}

is_warpscout_pid "$TARGET_PID" || exit 0

case "$JOB_TYPE" in
find-junk | find-sni | socks)
	kill -INT "$TARGET_PID" 2>/dev/null || true
	i=0
	while [ "$i" -lt 10 ] && is_warpscout_pid "$TARGET_PID"; do
		sleep 1
		i=$((i + 1))
	done
	;;
esac

if is_warpscout_pid "$TARGET_PID"; then
	kill -TERM "$TARGET_PID" 2>/dev/null || true
	i=0
	while [ "$i" -lt 5 ] && is_warpscout_pid "$TARGET_PID"; do
		sleep 1
		i=$((i + 1))
	done
fi

if is_warpscout_pid "$TARGET_PID"; then
	kill -KILL "$TARGET_PID" 2>/dev/null || true
fi
exit 0
