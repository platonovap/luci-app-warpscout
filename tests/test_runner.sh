#!/bin/sh
set -eu

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RUNNER="$ROOT_DIR/root/usr/libexec/warpscout/runner.sh"
MOCK="$ROOT_DIR/tests/mock-warpscout"
chmod +x "$RUNNER" "$MOCK"

TMP_TEST="$(mktemp -d)"
trap 'rm -rf "$TMP_TEST"' EXIT

run_case() {
	rc_name="$1"
	rc_scenario="$2"
	rc_type="$3"
	rc_timeout="$4"
	rc_expect_state="$5"

	jdir="$TMP_TEST/$rc_name"
	mkdir -p "$jdir"
	printf 'scan\n-p\nawg\n' >"$jdir/argv.list"
	cat >"$jdir/job.env" <<EOF
BIN='$MOCK'
JOB_TYPE='$rc_type'
TIMEOUT=$rc_timeout
GOMEMLIMIT='16MiB'
LOG_LIMIT_KB=16
LOCK_FILE='$TMP_TEST/lock'
STDOUT_FILE='$jdir/stdout.ndjson'
EOF
	printf '%s\n%s\n' "$rc_name" "$jdir" >"$TMP_TEST/lock"

	MOCK_SCENARIO="$rc_scenario" "$RUNNER" "$jdir"
	if ! grep -q "\"state\":\"$rc_expect_state\"" "$jdir/status.json"; then
		echo "FAIL $rc_name: expected $rc_expect_state, got $(cat "$jdir/status.json")"
		exit 1
	fi
	if [ -f "$TMP_TEST/lock" ]; then
		echo "FAIL $rc_name: lock file was not cleaned up"
		exit 1
	fi
	echo "PASS $rc_name ($rc_expect_state)"
}

run_case "case_success" "success" "scan" 10 "success"
run_case "case_no_result" "no_result" "scan" 10 "no_result"
run_case "case_all_torn" "all_torn" "scan" 10 "no_result"
run_case "case_fail_1" "fail_1" "scan" 10 "failed"
run_case "case_bad_flags" "bad_flags" "scan" 10 "failed"
run_case "case_oom_137" "oom_137" "scan" 10 "failed"
run_case "case_timeout_hang" "hang" "scan" 2 "timeout"
run_case "case_ignore_term" "ignore_term" "scan" 2 "timeout"

# Verify log truncation on huge_output
run_case "case_huge" "huge_output" "scan" 10 "failed"
ERR_SZ=$(wc -c <"$TMP_TEST/case_huge/stderr.log")
if [ "$ERR_SZ" -gt 16384 ]; then
	echo "FAIL case_huge: stderr.log size $ERR_SZ exceeds 16384"
	exit 1
fi
echo "PASS case_huge_log_limit ($ERR_SZ bytes)"

# Verify SIGINT is NOT ignored by child process
jdir="$TMP_TEST/case_sigint"
mkdir -p "$jdir"
printf 'find-junk\n' >"$jdir/argv.list"
cat >"$jdir/job.env" <<EOF
BIN='$MOCK'
JOB_TYPE='find-junk'
TIMEOUT=2
GOMEMLIMIT='16MiB'
LOG_LIMIT_KB=16
LOCK_FILE='$TMP_TEST/lock'
STDOUT_FILE='$jdir/stdout.log'
EOF
MOCK_SCENARIO="sigint_check" "$RUNNER" "$jdir"
if ! grep -q "GOT_SIGINT" "$jdir/stdout.log"; then
	echo "FAIL case_sigint: child did not receive SIGINT"
	exit 1
fi
echo "PASS case_sigint"

echo "ALL RUNNER TESTS PASSED"
