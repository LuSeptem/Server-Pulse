#!/bin/sh
# Per-user memory attribution must not sum RSS per process: shared pages
# (shared libraries, /dev/shm shards, forked workers) would be counted once
# for every mapping and make the per-user total exceed whole-machine usage.
set -eu
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_parent=$(CDPATH= cd -- "${TMPDIR:-/tmp}" && pwd)
test_tmp=$(mktemp -d "$test_parent/serverpulse-memory-test.XXXXXX")
case "$test_tmp" in
  "$test_parent"/serverpulse-memory-test.??????) ;;
  *) echo "Unexpected temporary directory"; exit 1 ;;
esac
trap 'rm -rf "$test_tmp"' EXIT HUP INT TERM

# Build a stat line with the fields the sampler reads after the comm field:
# utime ($12), stime ($13), starttime ($20, after "comm) ") and RSS ($22).
write_process() {
  fixture=$1
  pid=$2
  start=$3
  rss_pages=$4
  rss_anon_kib=$5
  pss_kib=$6
  process_dir="$fixture/proc/$pid"
  mkdir -p "$process_dir"
  printf '%s (python) S 1 1 1 0 -1 4194304 0 0 0 0 0 0 0 0 20 0 1 0 %s 0 %s\n' \
    "$pid" "$start" "$rss_pages" > "$process_dir/stat"
  {
    printf 'Name:\tpython\n'
    printf 'Uid:\t1000\t1000\t1000\t1000\n'
    if [ "$rss_anon_kib" != "-" ]; then
      printf 'RssAnon:\t%s kB\n' "$rss_anon_kib"
    fi
  } > "$process_dir/status"
  if [ "$pss_kib" != "-" ]; then
    {
      printf '00400000-00401000 r-xp 00000000 08:01 1 /usr/bin/python\n'
      printf 'Size: 4 kB\n'
      printf 'Rss: %s kB\n' "$rss_pages"
      printf 'Pss: %s kB\n' "$pss_kib"
      printf 'Pss_Anon: %s kB\n' "$pss_kib"
    } > "$process_dir/smaps_rollup"
  fi
}

# Source the real sampler against a synthetic /proc so the CPU/memory section
# and the final MEMORY_USER lines are exercised without Linux-specific tools.
run_sampler() {
  scenario=$1
  fixture="$test_tmp/$scenario"
  mkdir -p "$fixture/proc"
  printf 'cpu  100 0 100 1000 0 0 0 0 0 0\n' > "$fixture/proc/stat"
  printf 'MemTotal:       131072 kB\nMemAvailable:    65536 kB\n' > "$fixture/proc/meminfo"
  printf '0.00 0.00 0.00 1/1 1\n' > "$fixture/proc/loadavg"
  printf '100.00 0.00\n' > "$fixture/proc/uptime"
  if [ "$scenario" = shared ]; then
    # PSS 30000 for process 101; process 102 has unreadable smaps and falls
    # back to private anonymous memory (2000 kB). RSS would report 160000
    # KiB for each process and inflate the user total to 320000 KiB.
    write_process "$fixture" 101 1000 40000 10000 30000
    write_process "$fixture" 102 2000 40000 2000 -
  else
    # Both processes expose PSS and must be summed from Pss, not RSS.
    write_process "$fixture" 201 1000 40000 9999 30000
    write_process "$fixture" 202 2000 40000 9999 20000
  fi
  mkdir -p "$fixture/shm"
  cg="$fixture/cgroup"
  case "$scenario" in
    v2|incomplete)
      mkdir -p "$cg/user.slice/user-1000.slice" "$cg/user.slice/user-2000.slice"
      printf 'anon 1048576\nfile 99999999\nshmem 524288\n' > "$cg/user.slice/user-1000.slice/memory.stat"
      printf 'anon 0\nshmem 2097152\n' > "$cg/user.slice/user-2000.slice/memory.stat"
      if [ "$scenario" = incomplete ]; then mkdir "$cg/user.slice/user-3000.slice"; fi ;;
    v1|parent)
      mkdir -p "$cg/memory/user.slice"
      printf 'total_rss 99999999\ntotal_shmem 0\n' > "$cg/memory/user.slice/memory.stat"
      if [ "$scenario" = v1 ]; then
        mkdir "$cg/memory/user.slice/user-1000.slice"
        printf 'rss 1\ntotal_rss 3145728\ntotal_shmem 1048576\n' > "$cg/memory/user.slice/user-1000.slice/memory.stat"
      fi ;;
  esac
  sed "s#/proc/#$fixture/proc/#g; s#/dev/shm#$fixture/shm#g; s#/sys/fs/cgroup#$cg#g" "$repo_root/assets/serverpulse-sample.sh" > "$fixture/sampler.sh"

  timeout() {
    # UID, allocated blocks, device, inode, link count. UID 2000 has no PID.
    printf '1000 2048 1 42 2\n1000 2048 1 42 2\n1000 8 1 43 1\n2000 4096 1 44 1\n2000 0 1 45 1\n'
    [ "$scenario" = proportional ]
  }

  hostname() { printf 'memory-test-host\n'; }
  getconf() { printf '4096\n'; }
  sleep() { :; }
  getent() { printf 'monitor:x:1000:1000::/home/monitor:/bin/sh\n'; }
  nvidia-smi() { return 1; }
  df() { printf 'Filesystem Type 1K-blocks Used Available Capacity Mounted on\n'; }
  export TMPDIR="$fixture"
  (
    . "$fixture/sampler.sh"
  ) > "$fixture/output"
}

run_sampler shared
grep -qx 'MEMORY_USER_SOURCE=estimate' "$test_tmp/shared/output"
grep -qx 'SHM_USER_STATUS=partial' "$test_tmp/shared/output"
grep -qx "$(printf 'SHM_USER=2000\tUID 2000\t2.000000000')" "$test_tmp/shared/output"
grep -qx 'MEM_TOTAL_KIB=131072' "$test_tmp/shared/output"
grep -qx 'MEM_USED_KIB=65536' "$test_tmp/shared/output"
grep -qx 'MEM_PERCENT=50.0' "$test_tmp/shared/output"
grep -qx "$(printf 'MEMORY_USER=1000\tmonitor\t31.250\t2')" "$test_tmp/shared/output"
grep -qx 'MEMORY_USER_STATUS=partial' "$test_tmp/shared/output"
grep -qx 'MEMORY_USER_FALLBACK=1' "$test_tmp/shared/output"
if grep -q "$(printf 'MEMORY_USER=1000\tmonitor\t312.500')" "$test_tmp/shared/output"; then
  echo "FAIL shared: per-user memory still sums RSS"
  exit 1
fi
echo 'PASS shared: PSS attribution with RssAnon fallback'

run_sampler proportional
grep -qx 'SHM_USER_STATUS=ok' "$test_tmp/proportional/output"
grep -qx "$(printf 'SHM_USER=1000\tmonitor\t1.003906250')" "$test_tmp/proportional/output"
grep -qx "$(printf 'MEMORY_USER=1000\tmonitor\t48.828\t2')" "$test_tmp/proportional/output"
grep -qx 'MEMORY_USER_STATUS=ok' "$test_tmp/proportional/output"
grep -qx 'MEMORY_USER_FALLBACK=0' "$test_tmp/proportional/output"
echo 'PASS proportional: all processes attributed by PSS'

run_sampler v2
grep -qx 'MEMORY_USER_SOURCE=cgroup_v2' "$test_tmp/v2/output"
grep -qx "$(printf 'MEMORY_USER=1000\tmonitor\t1.500')" "$test_tmp/v2/output"
grep -qx "$(printf 'MEMORY_USER=2000\tUID 2000\t2.000')" "$test_tmp/v2/output"
[ "$(grep -c '^MEMORY_USER=' "$test_tmp/v2/output")" = 2 ]
echo 'PASS v2: anonymous and shmem only, no process double counting'
run_sampler v1
grep -qx 'MEMORY_USER_SOURCE=cgroup_v1' "$test_tmp/v1/output"
grep -qx "$(printf 'MEMORY_USER=1000\tmonitor\t4.000')" "$test_tmp/v1/output"
echo 'PASS v1: hierarchical counters'
for scenario in parent incomplete; do
  run_sampler "$scenario"
  grep -qx 'MEMORY_USER_SOURCE=process' "$test_tmp/$scenario/output"
  grep -qx "$(printf 'MEMORY_USER=1000\tmonitor\t48.828\t2')" "$test_tmp/$scenario/output"
  echo "PASS $scenario: fall back without mixing accounting methods"
done
