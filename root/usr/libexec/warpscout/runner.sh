#!/bin/sh
set -u

JOB_DIR="${1:-}"
if [ -z "$JOB_DIR" ] || [ ! -d "$JOB_DIR" ]; then
	exit 1
fi

BIN="/usr/bin/warpscout"
JOB_TYPE="scan"
TIMEOUT="900"
GOMEMLIMIT="32MiB"
LOG_LIMIT_KB="2048"
LOCK_FILE="/tmp/warpscout/lock"
STDOUT_FILE="$JOB_DIR/stdout.log"

if [ -f "$JOB_DIR/job.env" ]; then
	# shellcheck disable=SC1091
	. "$JOB_DIR/job.env"
fi

STDERR_FILE="$JOB_DIR/stderr.log"
PID_FILE="$JOB_DIR/pid"
STATUS_FILE="$JOB_DIR/status.json"
WATCHDOG_PID=""

now_ts() {
	date +%s
}

write_status() {
	ws_state="$1"
	ws_code="$2"
	ws_started="$3"
	ws_finished="$4"
	ws_tmp="$STATUS_FILE.tmp.$$"
	printf '{"state":"%s","exit_code":%s,"started_at":%s,"finished_at":%s}\n' \
		"$ws_state" "$ws_code" "$ws_started" "$ws_finished" >"$ws_tmp"
	mv -f "$ws_tmp" "$STATUS_FILE"
}

is_pid_alive() {
	ipa_pid="$1"
	[ -n "$ipa_pid" ] && kill -0 "$ipa_pid" 2>/dev/null
}

stop_pid_graceful() {
	spg_pid="$1"
	spg_type="$2"
	if ! is_pid_alive "$spg_pid"; then
		return 0
	fi
	case "$spg_type" in
	find-junk | find-sni | socks)
		kill -INT "$spg_pid" 2>/dev/null || true
		spg_i=0
		while [ "$spg_i" -lt 10 ] && is_pid_alive "$spg_pid"; do
			sleep 1
			spg_i=$((spg_i + 1))
		done
		;;
	esac
	if is_pid_alive "$spg_pid"; then
		kill -TERM "$spg_pid" 2>/dev/null || true
		spg_i=0
		while [ "$spg_i" -lt 5 ] && is_pid_alive "$spg_pid"; do
			sleep 1
			spg_i=$((spg_i + 1))
		done
	fi
	if is_pid_alive "$spg_pid"; then
		kill -KILL "$spg_pid" 2>/dev/null || true
	fi
}

# shellcheck disable=SC2317,SC2329
cleanup_lock() {
	if [ -n "$WATCHDOG_PID" ]; then
		kill "$WATCHDOG_PID" 2>/dev/null || true
	fi
	rm -f "$PID_FILE"
	if [ -f "$LOCK_FILE" ]; then
		cl_job="$(sed -n '2p' "$LOCK_FILE" 2>/dev/null || true)"
		if [ "$cl_job" = "$JOB_DIR" ] || [ -z "$cl_job" ]; then
			rm -f "$LOCK_FILE"
		fi
	fi
}

trap cleanup_lock EXIT

STARTED_AT="$(now_ts)"
write_status "running" "null" "$STARTED_AT" "null"

if [ "$TIMEOUT" -gt 0 ] 2>/dev/null; then
	(
		sleep "$TIMEOUT"
		if [ -f "$PID_FILE" ]; then
			wd_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
			if is_pid_alive "$wd_pid"; then
				: >"$JOB_DIR/timeout.flag"
				stop_pid_graceful "$wd_pid" "$JOB_TYPE"
			fi
		fi
	) &
	WATCHDOG_PID="$!"
fi

set --
if [ -f "$JOB_DIR/argv.list" ]; then
	while IFS= read -r arg || [ -n "$arg" ]; do
		set -- "$@" "$arg"
	done <"$JOB_DIR/argv.list"
fi

export GOMEMLIMIT
sh -c 'echo "$$" > "$1"; shift; exec "$@"' _ "$PID_FILE" "$BIN" "$@" >"$STDOUT_FILE" 2>"$STDERR_FILE"
EXIT_CODE=$?

if [ -n "$WATCHDOG_PID" ]; then
	kill "$WATCHDOG_PID" 2>/dev/null || true
	wait "$WATCHDOG_PID" 2>/dev/null || true
	WATCHDOG_PID=""
fi

if [ "$LOG_LIMIT_KB" -gt 0 ] 2>/dev/null; then
	MAX_BYTES=$((LOG_LIMIT_KB * 1024))
	if [ -f "$STDERR_FILE" ]; then
		ERR_SIZE=$(wc -c <"$STDERR_FILE" 2>/dev/null || echo 0)
		if [ "$ERR_SIZE" -gt "$MAX_BYTES" ] 2>/dev/null; then
			tail -c "$MAX_BYTES" "$STDERR_FILE" >"$STDERR_FILE.tmp.$$" 2>/dev/null && mv -f "$STDERR_FILE.tmp.$$" "$STDERR_FILE"
		fi
	fi
	if [ "$STDOUT_FILE" != "$JOB_DIR/stdout.ndjson" ] && [ -f "$STDOUT_FILE" ]; then
		OUT_SIZE=$(wc -c <"$STDOUT_FILE" 2>/dev/null || echo 0)
		if [ "$OUT_SIZE" -gt "$MAX_BYTES" ] 2>/dev/null; then
			tail -c "$MAX_BYTES" "$STDOUT_FILE" >"$STDOUT_FILE.tmp.$$" 2>/dev/null && mv -f "$STDOUT_FILE.tmp.$$" "$STDOUT_FILE"
		fi
	fi
fi

FINISHED_AT="$(now_ts)"
FINAL_STATE="failed"

if [ -f "$JOB_DIR/stop.flag" ]; then
	FINAL_STATE="stopped"
elif [ -f "$JOB_DIR/timeout.flag" ]; then
	FINAL_STATE="timeout"
elif [ "$EXIT_CODE" -eq 0 ]; then
	FINAL_STATE="success"
elif [ "$JOB_TYPE" = "scan" ] && [ "$EXIT_CODE" -eq 1 ] && [ -f "$STDOUT_FILE" ]; then
	if grep -q '"event":"done"' "$STDOUT_FILE" 2>/dev/null; then
		if grep -q '"working_count":0' "$STDOUT_FILE" 2>/dev/null || grep -q '"best":null' "$STDOUT_FILE" 2>/dev/null; then
			FINAL_STATE="no_result"
		fi
	fi
fi

write_status "$FINAL_STATE" "$EXIT_CODE" "$STARTED_AT" "$FINISHED_AT"
exit 0
