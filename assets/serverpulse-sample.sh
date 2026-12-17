#!/bin/sh
# Server Pulse protocol v2 canonical remote sampler.
# Keep this file POSIX sh and LF-only. It is used by both live collection
# and the future server-side agent.
LC_ALL=C
export LC_ALL
umask 077
echo "PROTOCOL_VERSION=2"
shell_tab=$(printf '\t')

snapshot_processes() {
  output=$1
  meta=$2
  collect_pss=$3
  skipped=0
  pss_fallback=0
  : > "$output" 2>/dev/null || return 1
  for process_dir in /proc/[0-9]*; do
    [ -d "$process_dir" ] || continue
    pid=${process_dir##*/}
    IFS= read -r process_stat < "$process_dir/stat" 2>/dev/null || {
      skipped=$((skipped+1))
      continue
    }
    process_fields=${process_stat##*) }
    set -- $process_fields
    [ "$#" -ge 22 ] || {
      skipped=$((skipped+1))
      continue
    }
    user_id=
    rss_anon_kib=
    while IFS="$shell_tab " read -r status_key status_value status_rest; do
      case "$status_key" in
        Uid:) user_id=$status_value ;;
        RssAnon:)
          rss_anon_kib=$status_value
          break
          ;;
      esac
    done < "$process_dir/status" 2>/dev/null
    case "$user_id:${12}:${13}:${20}:${22}" in
      *[!0-9:-]*|:*|*::* )
        skipped=$((skipped+1))
        continue
        ;;
    esac
    # Per-user memory uses PSS so pages shared by several processes (shared
    # libraries, /dev/shm model shards, forked workers) are counted once in
    # total. Older kernels without smaps_rollup and processes whose smaps are
    # unreadable fall back to RssAnon, which can count forked pages repeatedly.
    memory_kib=0
    if [ -n "$page_size" ]; then
      memory_kib=$(( ${22} * page_size / 1024 ))
    fi
    case "$rss_anon_kib" in
      ''|*[!0-9]*) ;;
      *) memory_kib=$rss_anon_kib ;;
    esac
    if [ "$collect_pss" = 1 ] && [ "${22}" -gt 0 ]; then
      pss_kib=
      if [ -r "$process_dir/smaps_rollup" ]; then
        while IFS=' ' read -r smaps_key smaps_value smaps_rest; do
          if [ "$smaps_key" = "Pss:" ]; then
            pss_kib=$smaps_value
            break
          fi
        done 2>/dev/null < "$process_dir/smaps_rollup"
      fi
      case "$pss_kib" in
        ''|*[!0-9]*) pss_fallback=$((pss_fallback+1)) ;;
        *) memory_kib=$pss_kib ;;
      esac
    fi
    printf '%s %s %s %s %s\n' "$pid" "${20}" "$user_id" "$(( ${12} + ${13} ))" "$memory_kib" >> "$output"
  done
  printf '%s %s\n' "$skipped" "$pss_fallback" > "$meta"
}

user_name() {
  resolved_name=
  if [ -n "$user_database" ] && [ -r "$user_database" ]; then
    while IFS=: read -r account_name account_password account_uid account_gid account_gecos account_home account_shell; do
      if [ "$account_uid" = "$1" ]; then
        resolved_name=$account_name
        break
      fi
    done < "$user_database"
  fi
  if [ -n "$resolved_name" ]; then
    printf '%s' "$resolved_name" | tr '\t\r\n' '   '
  else
    printf 'UID %s' "$1"
  fi
}

create_metrics_tmp() {
  metrics_tmp_previous_root=
  for metrics_tmp_root in "${TMPDIR:-/tmp}" /tmp /dev/shm; do
    [ "$metrics_tmp_root" != "$metrics_tmp_previous_root" ] || continue
    metrics_tmp_previous_root=$metrics_tmp_root
    metrics_tmp_candidate=$(mktemp -d "$metrics_tmp_root/serverpulse.XXXXXX" 2>/dev/null) || continue
    [ -n "$metrics_tmp_candidate" ] && [ -d "$metrics_tmp_candidate" ] || continue
    # Directory creation alone does not guarantee that files can be written.
    if (printf 'serverpulse\n' > "$metrics_tmp_candidate/.write-test") 2>/dev/null; then
      rm -f "$metrics_tmp_candidate/.write-test" 2>/dev/null
      printf '%s\n' "$metrics_tmp_candidate"
      return 0
    fi
    rm -f "$metrics_tmp_candidate/.write-test" 2>/dev/null || true
    rmdir "$metrics_tmp_candidate" 2>/dev/null || true
  done
  return 1
}

metrics_tmp=$(create_metrics_tmp || true)
if [ -n "$metrics_tmp" ]; then
  trap 'rm -rf "$metrics_tmp"' EXIT HUP INT TERM
fi

user_database=
if [ -n "$metrics_tmp" ] && command -v getent >/dev/null 2>&1 && getent passwd > "$metrics_tmp/passwd" 2>/dev/null; then
  user_database="$metrics_tmp/passwd"
elif [ -r /etc/passwd ]; then
  user_database=/etc/passwd
fi

read_cpu_sample() {
  IFS=' ' read -r cpu_label cpu_user cpu_nice cpu_system cpu_idle cpu_wait cpu_irq cpu_softirq cpu_steal cpu_rest < /proc/stat
  sampled_total=$((cpu_user+cpu_nice+cpu_system+cpu_idle+cpu_wait+cpu_irq+cpu_softirq+cpu_steal))
  sampled_idle=$((cpu_idle+cpu_wait))
}

# Use one accounting hierarchy for the whole sample. Never add process RSS
# to slice charges. File cache is reclaimable, but tmpfs/shmem is included.
read_user_slices() {
  slice_root=$1
  set --
  for slice in "$slice_root"/user-[0-9]*.slice; do
    [ -r "$slice/memory.stat" ] || return 1
    set -- "$@" "$slice/memory.stat"
  done
  [ "$#" -gt 0 ] || return 1
  awk -v anon_key="$anon_key" -v shm_key="$shm_key" '
    FNR == 1 {
      n = split(FILENAME, parts, "/")
      uid = parts[n-1]
      sub(/^user-/, "", uid)
      sub(/\.slice$/, "", uid)
      if (uid !~ /^[0-9]+$/) exit 1
    }
    $1 == anon_key && $2 ~ /^[0-9]+$/ { anon[uid]=$2 }
    $1 == shm_key && $2 ~ /^[0-9]+$/ { shm[uid]=$2 }
    END {
      for (id in anon) {
        if (!(id in shm)) exit 1
        count++
        if (anon[id]+shm[id] > 0) printf "%s %.3f\n", id, (anon[id]+shm[id])/1048576
      }
      if (!count || count != ARGC-1) exit 1
    }' "$@" 2>/dev/null
}

memory_source=process
anon_key=anon
shm_key=shmem
if slice_rows=$(read_user_slices /sys/fs/cgroup/user.slice); then
  memory_source=cgroup_v2
else
  anon_key=total_rss
  shm_key=total_shmem
  if slice_rows=$(read_user_slices /sys/fs/cgroup/memory/user.slice); then
    memory_source=cgroup_v1
  fi
fi
collect_memory=0
if [ "$memory_source" = process ]; then collect_memory=1; fi
page_size=$(getconf PAGESIZE 2>/dev/null || true)
process_collection=0
read_cpu_sample
total_before_1=$sampled_total
idle_before_1=$sampled_idle
if [ -n "$metrics_tmp" ] && snapshot_processes "$metrics_tmp/processes-1" "$metrics_tmp/skipped-1" 0; then
  process_collection=1
fi
read_cpu_sample
total_after_1=$sampled_total
idle_after_1=$sampled_idle
sleep 0.2
read_cpu_sample
total_before_2=$sampled_total
idle_before_2=$sampled_idle
if [ "$process_collection" -eq 1 ] && snapshot_processes "$metrics_tmp/processes-2" "$metrics_tmp/skipped-2" "$collect_memory"; then
  process_collection=2
fi
read_cpu_sample
total_after_2=$sampled_total
idle_after_2=$sampled_idle

total_delta_doubled=$((total_before_2+total_after_2-total_before_1-total_after_1))
idle_delta_doubled=$((idle_before_2+idle_after_2-idle_before_1-idle_after_1))
cpu=$(awk -v dt="$total_delta_doubled" -v di="$idle_delta_doubled" 'BEGIN { if (dt > 0) { value=(dt-di)*100/dt; if (value < 0) value=0; if (value > 100) value=100; printf "%.1f", value } else print "0.0" }')
mem_total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
mem_available=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
mem_used=$((mem_total-mem_available))
mem_percent=$(awk -v u="$mem_used" -v t="$mem_total" 'BEGIN { if (t > 0) printf "%.1f", u*100/t; else print "0.0" }')
set -- $(cat /proc/loadavg)
echo "HOSTNAME=$(hostname)"
echo "CPU_PERCENT=$cpu"
echo "MEM_TOTAL_KIB=$mem_total"
echo "MEM_USED_KIB=$mem_used"
echo "MEM_PERCENT=$mem_percent"
echo "LOAD_1=$1"
echo "LOAD_5=$2"
echo "LOAD_15=$3"
echo "UPTIME_SECONDS=$(cut -d. -f1 /proc/uptime)"

process_status=unavailable
process_skipped=0
pss_fallback=0
if [ "$process_collection" -eq 2 ] && [ -n "$page_size" ]; then
  skipped_1=0
  skipped_2=0
  pss_fallback_1=0
  read -r skipped_1 pss_fallback_1 2>/dev/null < "$metrics_tmp/skipped-1" || true
  read -r skipped_2 pss_fallback 2>/dev/null < "$metrics_tmp/skipped-2" || true
  process_skipped=$((skipped_1+skipped_2))
  if [ "$process_skipped" -eq 0 ]; then process_status=ok; else process_status=partial; fi
  awk 'NR==FNR { first[$1 SUBSEP $2]=$4; next }
       {
         key=$1 SUBSEP $2;
         if (key in first) {
           delta=$4-first[key];
           if (delta > 0) { cpu[$3]+=delta; cpu_pcount[$3]++ }
         }
         if (collect_memory && $5 > 0) { memory[$3]+=$5; mem_pcount[$3]++ }
       }
       END {
         for (uid in cpu) print uid, cpu[uid], (cpu_pcount[uid] > 0 ? cpu_pcount[uid] : 1) > cpu_file;
         for (uid in memory) print uid, memory[uid], (mem_pcount[uid] > 0 ? mem_pcount[uid] : 1) > memory_file
       }' \
      collect_memory="$collect_memory" cpu_file="$metrics_tmp/cpu-users" memory_file="$metrics_tmp/memory-users" \
      "$metrics_tmp/processes-1" "$metrics_tmp/processes-2" 2>/dev/null || process_status=partial

  if [ -f "$metrics_tmp/cpu-users" ]; then
    while read user_id ticks pcount; do
      [ -n "$user_id" ] || continue
      user_percent=$(awk -v ticks="$ticks" -v total_delta_doubled="$total_delta_doubled" 'BEGIN { if (total_delta_doubled > 0) printf "%.3f", ticks*200/total_delta_doubled; else print "0.000" }')
      printf 'CPU_USER=%s\t%s\t%s\t%s\n' "$user_id" "$(user_name "$user_id")" "$user_percent" "${pcount:-1}"
    done < "$metrics_tmp/cpu-users"
  fi
  if [ "$memory_source" = process ] && [ -f "$metrics_tmp/memory-users" ]; then
    while read user_id memory_kib pcount; do
      [ -n "$user_id" ] || continue
      user_mib=$(awk -v kib="$memory_kib" 'BEGIN { printf "%.3f", kib/1024 }')
      printf 'MEMORY_USER=%s\t%s\t%s\t%s\n' "$user_id" "$(user_name "$user_id")" "$user_mib" "${pcount:-1}"
    done < "$metrics_tmp/memory-users"
  fi
fi
memory_status=$process_status
if [ "$memory_source" != process ]; then
  memory_status=ok
  printf '%s\n' "$slice_rows" | while read -r user_id user_mib; do
    [ -n "$user_id" ] || continue
    printf 'MEMORY_USER=%s\t%s\t%s\n' "$user_id" "$(user_name "$user_id")" "$user_mib"
  done
elif [ "$process_status" != unavailable ] && [ "$pss_fallback" -gt 0 ]; then
  memory_status=partial
  memory_source=estimate
fi
echo "MEMORY_USER_SOURCE=$memory_source"
echo "CPU_USER_STATUS=$process_status"
echo "CPU_USER_SKIPPED=$process_skipped"
echo "MEMORY_USER_STATUS=$memory_status"
echo "MEMORY_USER_SKIPPED=$process_skipped"
echo "MEMORY_USER_FALLBACK=$pss_fallback"

# File ownership and process PSS overlap. Report allocated 512-byte blocks
# separately, including unmapped files, without sending paths over SSH.
sample_shm() {
  if [ ! -d /dev/shm ] || ! command -v timeout >/dev/null 2>&1; then
    echo "SHM_USER_STATUS=unavailable"
    return
  fi
  {
    if timeout 2 find /dev/shm -xdev -path "${metrics_tmp:-/nonexistent}" -prune -o \
        -type f -printf '%U %b %D %i %n\n' 2>/dev/null; then
      echo complete
    fi
  } | awk '
    $1 == "complete" { complete=1; next }
    NF == 5 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ {
      if ($5 > 1 && seen[$3 SUBSEP $4]++) next
      if ($2 > 0) blocks[$1]+=$2
      scanned=1
    }
    END {
      for (uid in blocks) printf "%s %.9f\n", uid, blocks[uid]/2048
      print "status", (complete ? "ok" : scanned ? "partial" : "unavailable")
    }' | while read -r owner amount; do
      if [ "$owner" = status ]; then
        echo "SHM_USER_STATUS=$amount"
      else
        printf 'SHM_USER=%s\t%s\t%s\n' "$owner" "$(user_name "$owner")" "$amount"
      fi
    done
}
sample_shm

echo "GPUS_BEGIN"
gpu_query_status=unavailable
gpu_metrics_status=
if command -v nvidia-smi >/dev/null 2>&1; then
  gpu_fields=index,name,uuid,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw,power.limit,fan.speed
  # GPU metric output is small. Keep it in memory so a full filesystem cannot
  # hide otherwise readable GPUs, even when no attribution workspace is usable.
  if gpu_metrics_raw=$(nvidia-smi --query-gpu="$gpu_fields" --format=csv,noheader,nounits 2>/dev/null); then
    gpu_metrics_status=ok
  else
    # Numeric selection avoids UUID enumeration failing on another broken GPU.
    gpu_metrics_status=partial
    gpu_inventory=$(nvidia-smi -L 2>/dev/null || true)
    gpu_ids=$(printf '%s\n' "$gpu_inventory" | sed -n 's/^GPU \([0-9][0-9]*\):.*/\1/p')
    for gpu_id in $gpu_ids; do
      gpu_metric_device_raw=$(nvidia-smi -i "$gpu_id" --query-gpu="$gpu_fields" --format=csv,noheader,nounits 2>/dev/null || true)
      gpu_metrics_raw="$gpu_metrics_raw
$gpu_metric_device_raw"
    done
  fi
  # Exclude stdout diagnostics and duplicate indices from bulk/individual retries.
  gpu_metric_rows=$(printf '%s\n' "$gpu_metrics_raw" | awk -F, 'NF >= 10 && $1 ~ /^[[:space:]]*[0-9]+[[:space:]]*$/ {
    index_key = $1 + 0;
    if (!seen[index_key]++) print
  }')
  if [ "$gpu_metrics_status" != ok ] && [ -z "$gpu_metric_rows" ]; then
    gpu_metrics_status=unavailable
  fi
  printf '%s\n' "$gpu_metric_rows"
  if [ -n "$metrics_tmp" ]; then
    (if [ -n "$gpu_metric_rows" ]; then
      printf '%s\n' "$gpu_metric_rows" > "$metrics_tmp/gpus"
    else
      : > "$metrics_tmp/gpus"
    fi) 2>/dev/null || true
  fi
fi
echo "GPUS_END"
[ -z "$gpu_metrics_status" ] || echo "GPU_QUERY_STATUS=$gpu_metrics_status"

if [ -n "$metrics_tmp" ] && [ -s "$metrics_tmp/gpus" ]; then
  : > "$metrics_tmp/gpu-users"
  : > "$metrics_tmp/gpu-unmapped"
  gpu_process_fields=gpu_uuid,pid,used_gpu_memory
  gpu_process_success=0
  awk -F, '{ print $1 + 0 }' "$metrics_tmp/gpus" > "$metrics_tmp/gpu-readable-ids"
  if nvidia-smi --query-compute-apps="$gpu_process_fields" --format=csv,noheader,nounits > "$metrics_tmp/gpu-processes-raw" 2>/dev/null; then
    gpu_query_status=ok
    gpu_process_success=1
    while read -r gpu_id; do
      printf 'GPU_USER_STATUS_%s=ok\n' "$gpu_id"
    done < "$metrics_tmp/gpu-readable-ids"
  else
    # Process queries can fail on the same inaccessible card as metrics.
    # Retry only the readable indices, including GPUs with no compute process.
    gpu_query_status=ok
    while read -r gpu_id; do
      if nvidia-smi -i "$gpu_id" --query-compute-apps="$gpu_process_fields" --format=csv,noheader,nounits > "$metrics_tmp/gpu-processes-device" 2>/dev/null; then
        gpu_device_status=ok
        gpu_process_success=1
      else
        gpu_query_status=partial
        gpu_device_status=unavailable
        if awk -F, 'NF == 3 && $2 ~ /^[[:space:]]*[0-9]+[[:space:]]*$/ { found=1 } END { exit !found }' "$metrics_tmp/gpu-processes-device"; then
          gpu_device_status=partial
        fi
      fi
      printf 'GPU_USER_STATUS_%s=%s\n' "$gpu_id" "$gpu_device_status"
      cat "$metrics_tmp/gpu-processes-device" >> "$metrics_tmp/gpu-processes-raw"
    done < "$metrics_tmp/gpu-readable-ids"
  fi
  # Failed queries can contain diagnostics or repeat rows returned by retries.
  # Keep one row per UUID/PID; multiple processes of the same user still sum.
  awk -F, 'NF == 3 && $2 ~ /^[[:space:]]*[0-9]+[[:space:]]*$/ {
    for (i=1; i<=3; i++) gsub(/^[[:space:]]+|[[:space:]]+$/, "", $i);
    rows[$1 SUBSEP $2]=$1 "," $2 "," $3
  } END { for (key in rows) print rows[key] }' "$metrics_tmp/gpu-processes-raw" > "$metrics_tmp/gpu-processes"
  if [ "$gpu_process_success" -eq 0 ] && [ ! -s "$metrics_tmp/gpu-processes" ]; then
    gpu_query_status=unavailable
  fi
  if [ "$gpu_query_status" != unavailable ]; then
    while IFS=, read gpu_uuid gpu_pid gpu_memory extra; do
      gpu_uuid=$(printf '%s' "$gpu_uuid" | awk '{$1=$1; print}')
      gpu_pid=$(printf '%s' "$gpu_pid" | awk '{$1=$1; print}')
      gpu_memory=$(printf '%s' "$gpu_memory" | awk '{$1=$1; print}')
      case "$gpu_pid:$gpu_memory" in
        *[!0-9.:]*|:*|*::* )
          printf '%s\n' "$gpu_uuid" >> "$metrics_tmp/gpu-unmapped"
          gpu_query_status=partial
          continue
          ;;
      esac
      gpu_uid=$(awk -v wanted_pid="$gpu_pid" '$1 == wanted_pid { print $3; exit }' "$metrics_tmp/processes-2" 2>/dev/null)
      if [ -z "$gpu_uid" ]; then
        gpu_uid=$(awk '/^Uid:/ { print $2; exit }' "/proc/$gpu_pid/status" 2>/dev/null || true)
      fi
      if [ -n "$gpu_uid" ]; then
        printf '%s\t%s\t%s\n' "$gpu_uuid" "$gpu_uid" "$gpu_memory" >> "$metrics_tmp/gpu-users"
      else
        printf '%s\n' "$gpu_uuid" >> "$metrics_tmp/gpu-unmapped"
        gpu_query_status=partial
      fi
    done < "$metrics_tmp/gpu-processes"

    awk -F '\t' '{ total[$1 SUBSEP $2]+=$3; pcount[$1 SUBSEP $2]++ } END { for (key in total) { split(key, fields, SUBSEP); print fields[1] "\t" fields[2] "\t" total[key] "\t" pcount[key] } }' \
      "$metrics_tmp/gpu-users" > "$metrics_tmp/gpu-user-totals" 2>/dev/null || gpu_query_status=partial
    while IFS="$shell_tab" read gpu_uuid user_id user_mib pcount; do
      [ -n "$gpu_uuid" ] || continue
      printf 'GPU_USER=%s\t%s\t%s\t%s\t%s\n' "$gpu_uuid" "$user_id" "$(user_name "$user_id")" "$user_mib" "${pcount:-1}"
    done < "$metrics_tmp/gpu-user-totals"
    awk '{ count[$0]++ } END { for (uuid in count) print uuid "\t" count[uuid] }' "$metrics_tmp/gpu-unmapped" 2>/dev/null | \
      while IFS="$shell_tab" read gpu_uuid count; do
        [ -n "$gpu_uuid" ] && printf 'GPU_UNMAPPED=%s\t%s\n' "$gpu_uuid" "$count"
      done
  fi
fi
echo "GPU_USER_STATUS=$gpu_query_status"

echo "DISKS_BEGIN"
df -kTP 2>/dev/null | awk '
NR > 1 {
  if (NF >= 7) { dev = $1; fstype = $2; total = $3; used = $4; mount = $7 }
  else if (NF == 6) { dev = $1; fstype = ""; total = $2; used = $3; mount = $6 }
  else { next }
  if (dev ~ /^(tmpfs|devtmpfs|overlay|shm|none|udev|squashfs|cgroup|ramfs|aufs|proc|sysfs|devpts|mqueue|hugetlbfs|binfmt_misc|configfs|securityfs|pstore|debugfs|tracefs|bpf|autofs|efivarfs|nsfs)/) next
  if (fstype ~ /^(tmpfs|devtmpfs|overlay|squashfs|proc|sysfs|devpts|mqueue|hugetlbfs|securityfs|debugfs|tracefs|configfs|fusectl|efivarfs|bpf|nsfs|ramfs|cgroup|autofs|binfmt_misc|pstore|iso9660)/) next
  if (mount ~ /^\/(proc|sys|dev|run|boot\/efi)(\/|$)/) next
  if (total + 0 <= 0) next
  printf "%s\t%s\t%s\t%s\t%s\n", dev, mount, total, used, fstype
}'
echo "DISKS_END"
