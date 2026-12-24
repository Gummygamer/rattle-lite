# SPDX-License-Identifier: Apache-2.0
# Choose a concurrency ceiling before starting a lazy request.
lazy_resources() {
  local cpu available group limit used quota period jobs
  cpu=$(nproc)
  available=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
  group=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)
  while [[ $group == /sys/fs/cgroup/* && -d $group ]]; do
    if [[ -r $group/memory.max && -r $group/memory.current ]]; then
      read -r limit < "$group/memory.max"
      read -r used < "$group/memory.current"
      if [[ $limit != max ]] && (( (limit-used)/1024 < available )); then
        available=$(( (limit-used)/1024 ))
      fi
    fi
    if [[ -r $group/cpu.max ]]; then
      read -r quota period < "$group/cpu.max"
      if [[ $quota != max ]] && (( (quota+period-1)/period < cpu )); then
        cpu=$(( (quota+period-1)/period ))
      fi
    fi
    group=${group%/*}
  done
  # Stage 1 budgets 4 GiB per worker. Leave 2 GiB for the desktop.
  jobs=$(( (available-2097152)/4194304 ))
  if (( jobs < 1 )); then jobs=1; fi
  if (( jobs > cpu )); then jobs=$cpu; fi
  if [[ -n ${RATTLE_MAX_JOBS:-} ]]; then
    [[ $RATTLE_MAX_JOBS =~ ^[1-9][0-9]{0,5}$ ]] || { echo "Invalid RATTLE_MAX_JOBS" >&2; return 2; }
    if (( jobs > RATTLE_MAX_JOBS )); then jobs=$RATTLE_MAX_JOBS; fi
  fi
  export RATTLE_LITE_JOBS=$jobs JOBS=$jobs CARGO_BUILD_JOBS=$jobs
  echo "Lazy build: up to $jobs jobs ($cpu CPUs, $((available/1024)) MiB available)" >&2
}
