#!/bin/bash -eux

# Build one CI phase, leaving time to upload a checkpoint before the job limit.

_target_cpu="${1:-x86_64}"
_stage_minutes="${2:-0}"

_root_dir="$(dirname "$(greadlink -f "$0")")"
source "$_root_dir/devutils/shared.sh"
epoch_job_start=$(cat "$_root_dir/epoch_job_start.txt")
# Leave one hour of the six-hour job limit for setup and artifact upload.
_remaining_time=$(( 360*60 - 60*60 - $(date +%s) + epoch_job_start ))

# Zero preserves the normal job-based budget; a positive value caps compile time.
case "$_stage_minutes" in
    ''|*[!0-9]*) echo "stage_minutes must be a nonnegative integer" >&2; exit 2 ;;
esac
if [ "$_stage_minutes" -gt 0 ] && [ "$((_stage_minutes * 60))" -lt "$_remaining_time" ]; then
    _remaining_time=$((_stage_minutes * 60))
fi

if [ "$_remaining_time" -le 0 ]; then
    echo "No build time left in this job (remaining: ${_remaining_time}s)." >&2
    exit 1
fi

cd "$_src_dir"

echo $(date +%s) | tee -a "$_root_dir/build_times_$_target_cpu.log"
echo "status=running" >> $GITHUB_OUTPUT

export SCCACHE_CACHE_SIZE=1G

# Send only one SIGTERM to the process group. Depot tools ignores it while
# Siso stops and persists hashfs/deps. SIGKILL is only a hung-cleanup fallback;
# its exit code is not accepted as a checkpoint below.
_error_code=0
timeout -k 7m -s SIGTERM "${_remaining_time}s" \
    "$_root_dir/devutils/shared.sh" build chrome/installer/mac || _error_code=$?

# Keep Siso's state validation diagnostics across runner boundaries.
if [ -f out/Default/siso.INFO ]; then
    cp out/Default/siso.INFO "$_root_dir/siso_${_target_cpu}.log"
    grep -E 'initial|invalidate|old local|fs state|hashfs|state file' out/Default/siso.INFO | head -80 || true
fi

[ "$_error_code" -eq 124 ] && exit 0
[ "$_error_code" -ne 0 ] && exit "$_error_code"

echo $(date +%s) | tee "$_root_dir/build_finished_$_target_cpu.log"
echo "status=finished" >> $GITHUB_OUTPUT
