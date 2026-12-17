<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import type { DiskAttributionRecord, MetricSnapshot, UserUsageStatus } from '../types'
import type { UserUsageTargetInfo } from '../composables/useUserUsagePopup'

const props = defineProps<{
  target: UserUsageTargetInfo | null
  snapshot?: MetricSnapshot
  isPinned: boolean
  expanded: boolean
  coords: { x: number; y: number; maxHeight?: number }
  diskAttribution?: DiskAttributionRecord | null
}>()

const emit = defineEmits<{
  close: []
  toggleExpand: []
  mouseenter: []
  mouseleave: []
}>()

interface FormattedUserRow {
  key: string
  name: string
  processCount?: number | null
  displayValue: string
  sortValue: number
}

const showShm = ref(false)
const memorySource = computed(() => props.target?.kind === 'memory' ? props.snapshot?.memoryUserSource : null)
const usesSlices = computed(() => memorySource.value === 'cgroup_v2' || memorySource.value === 'cgroup_v1')
watch(() => props.target, () => { showShm.value = false })
const shmTotal = computed(() => (props.snapshot?.shmUsers ?? []).reduce((sum, u) => sum + u.usedMib, 0))
function formatShm(mib: number) {
  if (mib >= 1024) return `${(mib / 1024).toFixed(2)} GiB`
  if (mib >= 1) return `${mib.toFixed(1)} MiB`
  return `${mib * 1024} KiB`
}

const title = computed(() => {
  if (!props.target) return ''
  if (props.target.kind === 'disk') {
    return `${props.target.serverLabel} · DISK ${props.target.mount} · 用户占用`
  }
  if (props.target.kind === 'cpu') {
    return `${props.target.serverLabel} · CPU · 用户占用`
  }
  if (props.target.kind === 'memory') {
    return `${props.target.serverLabel} · MEM · 用户占用`
  }
  const gpuName = props.target.gpuName ? ` ${props.target.gpuName}` : ''
  return `${props.target.serverLabel} · GPU ${props.target.gpuIndex ?? 0}${gpuName} · 显存占用`
})

const status = computed<UserUsageStatus>(() => {
  if (!props.snapshot || !props.target) return 'unavailable'
  if (props.target.kind === 'disk') {
    return props.diskAttribution?.status ?? 'unavailable'
  }
  if (props.target.kind === 'cpu') {
    return props.snapshot.cpuUserStatus ?? 'unavailable'
  }
  if (props.target.kind === 'memory') {
    if (showShm.value) return props.snapshot.shmUserStatus ?? 'unavailable'
    return props.snapshot.memoryUserStatus ?? 'unavailable'
  }
  const gpu = props.snapshot.gpus?.find((g) => g.index === props.target?.gpuIndex)
  return gpu?.userMemoryStatus ?? 'unavailable'
})

const statusLabel = computed(() => {
  switch (status.value) {
    case 'ok':
      return '完整'
    case 'partial':
      return '部分可用'
    default:
      return '不可用'
  }
})

const userRows = computed<FormattedUserRow[]>(() => {
  if (!props.snapshot || !props.target) return []

  if (props.target.kind === 'disk') {
    const record = props.diskAttribution
    if (!record) return []
    return record.users
      .map((u) => ({
        key: `disk-${u.uid || u.name}`,
        name: u.name || `UID ${u.uid}`,
        processCount: null,
        displayValue: `${(u.usedMib / 1024).toFixed(1)} GB`,
        sortValue: u.usedMib,
      }))
      .sort((a, b) => b.sortValue - a.sortValue)
  }

  if (props.target.kind === 'cpu') {
    const users = props.snapshot.cpuUsers || []
    return users
      .map((u) => ({
        key: `cpu-${u.uid || u.name}`,
        name: u.name || `UID ${u.uid}`,
        processCount: u.processCount,
        displayValue: `${u.percent.toFixed(1)}%`,
        sortValue: u.percent,
      }))
      .filter((r) => r.sortValue > 0.01)
      .sort((a, b) => b.sortValue - a.sortValue)
  }

  if (props.target.kind === 'memory') {
    if (showShm.value) {
      return (props.snapshot.shmUsers ?? []).map(u => ({
        key: `shm-${u.uid}`,
        name: u.name || `UID ${u.uid}`,
        displayValue: formatShm(u.usedMib),
        sortValue: u.usedMib,
      })).sort((a, b) => b.sortValue - a.sortValue)
    }
    const users = props.snapshot.memoryUsers || []
    const total = props.snapshot.memoryTotalMib || 0
    return users
      .map((u) => {
        const pct = u.percent != null ? u.percent : total > 0 ? (u.usedMib / total) * 100 : 0
        return {
          key: `mem-${u.uid || u.name}`,
          name: u.name || `UID ${u.uid}`,
          processCount: u.processCount,
          displayValue: `${(u.usedMib / 1024).toFixed(1)} GB · ${pct.toFixed(1)}%`,
          sortValue: u.usedMib,
        }
      })
      .filter((r) => r.sortValue > 0.01)
      .sort((a, b) => b.sortValue - a.sortValue)
  }

  // VRAM
  const gpu = props.snapshot.gpus?.find((g) => g.index === props.target?.gpuIndex)
  if (!gpu) return []
  const users = gpu.userMemory || []
  const total = gpu.memoryTotalMib || 0
  return users
    .map((u) => {
      const pct = u.percent != null ? u.percent : total > 0 ? (u.usedMib / total) * 100 : 0
      return {
        key: `gpu-${gpu.index}-${u.uid || u.name}`,
        name: u.name || `UID ${u.uid}`,
        processCount: u.processCount,
        displayValue: `${(u.usedMib / 1024).toFixed(1)} GB · ${pct.toFixed(1)}%`,
        sortValue: u.usedMib,
      }
    })
    .filter((r) => r.sortValue > 0.01)
    .sort((a, b) => b.sortValue - a.sortValue)
})

const visibleRows = computed(() => {
  if (props.expanded) return userRows.value
  return userRows.value.slice(0, 8)
})

const systemRow = computed(() => {
  if (showShm.value) return null
  if (!props.snapshot || !props.target || status.value === 'unavailable') {
    return null
  }
  if (props.target.kind === 'disk') {
    const record = props.diskAttribution
    if (!record || record.status === 'unavailable' || record.usedMib == null) return null
    const usersSum = record.users.reduce((acc, u) => acc + u.usedMib, 0)
    const sys = Math.max(0, record.usedMib - usersSum)
    const pct = record.totalMib ? (sys / record.totalMib) * 100 : 0
    return { name: '系统 / 未归属', displayValue: `${(sys / 1024).toFixed(1)} GB · ${pct.toFixed(1)}%` }
  }
  if (props.target.kind === 'cpu') {
    const totalCpu = props.snapshot.cpuPercent || 0
    const usersSum = userRows.value.reduce((acc, r) => acc + r.sortValue, 0)
    const sys = Math.max(0, totalCpu - usersSum)
    return {
      name: '系统 / 未归属',
      displayValue: `${sys.toFixed(1)}%`,
    }
  }
  if (props.target.kind === 'memory') {
    const totalUsed = props.snapshot.memoryUsedMib || 0
    const totalMem = props.snapshot.memoryTotalMib || 0
    const usersSum = userRows.value.reduce((acc, r) => acc + r.sortValue, 0)
    if (usersSum > totalUsed) {
      return { name: '用户合计超出整机已用', displayValue: `${((usersSum - totalUsed) / 1024).toFixed(1)} GB` }
    }
    const sys = Math.max(0, totalUsed - usersSum)
    const pct = totalMem > 0 ? (sys / totalMem) * 100 : 0
    return {
      name: '系统 / 未归属',
      displayValue: `${(sys / 1024).toFixed(1)} GB · ${pct.toFixed(1)}%`,
    }
  }
  // VRAM
  const gpu = props.snapshot.gpus?.find((g) => g.index === props.target?.gpuIndex)
  if (!gpu) return null
  const totalUsed = gpu.memoryUsedMib || 0
  const totalVram = gpu.memoryTotalMib || 0
  const usersSum = userRows.value.reduce((acc, r) => acc + r.sortValue, 0)
  const sys = Math.max(0, totalUsed - usersSum)
  const pct = totalVram > 0 ? (sys / totalVram) * 100 : 0
  return {
    name: '系统 / 未归属',
    displayValue: `${(sys / 1024).toFixed(1)} GB · ${pct.toFixed(1)}%`,
  }
})

const footnote = computed(() => {
  if (showShm.value) return '/dev/shm 按文件属主统计，与进程内存可能重叠。'
  if (usesSlices.value) return '按用户 cgroup 统计匿名内存和共享内存，与 SHM 可能重叠。'
  if (memorySource.value === 'estimate') return '部分进程无法读取 PSS，共享页可能重复计算，请勿累加。'
  if (props.isPinned) {
    return '* 点击服务器卡片任意区域或右上角关闭按钮可解除固定'
  }
  return '* 单击服务器卡片对应区域可固定详细信息'
})
</script>

<template>
  <Teleport to="body">
    <div
      v-if="target"
      class="user-usage-popup"
      :class="{ 'is-pinned': isPinned }"
      :style="{
        left: `${coords.x}px`,
        top: `${coords.y}px`,
        maxHeight: coords.maxHeight ? `${coords.maxHeight}px` : undefined,
        overflowY: coords.maxHeight ? 'auto' : undefined,
      }"
      @mouseenter="emit('mouseenter')"
      @mouseleave="emit('mouseleave')"
    >
      <header class="user-popup-header">
        <div class="user-popup-title-area">
          <span class="user-popup-title" :title="title">{{ title }}</span>
          <span class="user-popup-mode-badge" :class="{ pinned: isPinned }">
            {{ isPinned ? '● 已固定' : '预览' }}
          </span>
        </div>
        <button
          type="button"
          class="user-popup-close-btn"
          title="关闭 / 取消固定"
          @click="emit('close')"
        >
          ×
        </button>
      </header>

      <div v-if="target.kind === 'memory'" class="memory-switch">
        <button type="button" :aria-pressed="!showShm" @click="showShm = false">
          {{ usesSlices ? '用户内存 · cgroup' : memorySource === 'estimate' ? '进程内存 · 估算' : '进程内存' }}
        </button>
        <button type="button" :aria-pressed="showShm" @click="showShm = true">
          SHM · {{ snapshot?.shmUserStatus === 'ok' ? formatShm(shmTotal) : snapshot?.shmUserStatus === 'partial' ? '部分可用' : '不可用' }}
        </button>
      </div>

      <div class="user-popup-status-bar">
        <span class="user-popup-status" :class="'status-' + status">
          {{ statusLabel }}
        </span>
        <span class="user-popup-count">
          {{ status === 'unavailable' ? '用户明细不可用' : showShm ? `${userRows.length} 位属主 · 已统计 ${formatShm(shmTotal)}` : usesSlices ? `${userRows.length} 个用户分组` : target?.kind === 'disk'
            ? `已扫描 ${userRows.length} 位用户`
            : `${userRows.length} 位用户活跃` }}
        </span>
        <span v-if="target?.kind === 'disk' && diskAttribution" class="user-popup-count">
          {{ new Date(diskAttribution.scannedAt).toLocaleDateString() }} 扫描
        </span>
        <span v-if="target?.kind === 'disk' && !diskAttribution" class="user-popup-count">需服务端 agent 或手动扫描</span>
      </div>

      <div class="user-popup-content">
        <div v-if="userRows.length === 0" class="user-popup-empty">
          {{ status === 'unavailable' ? '用户占用数据采集失败，暂无法显示明细。' : showShm ? '未发现占用空间的文件' : target?.kind === 'disk' ? '暂无用户占用数据' : '暂无用户活跃进程' }}
        </div>

        <div v-else class="user-rows-list">
          <div
            v-for="row in visibleRows"
            :key="row.key"
            class="user-usage-row"
          >
            <span class="user-name" :title="row.name">
              {{ row.name }}
              <span v-if="row.processCount && row.processCount >= 2" class="user-proc-count">(x{{ row.processCount }})</span>
            </span>
            <span class="user-value">{{ row.displayValue }}</span>
          </div>

          <button
            v-if="userRows.length > 8"
            type="button"
            class="user-expand-toggle"
            @click="emit('toggleExpand')"
          >
            {{ expanded ? '收起列表' : `+ 展开其它 ${userRows.length - 8} 位用户` }}
          </button>
        </div>

        <div v-if="systemRow" class="user-popup-divider" />

        <div v-if="systemRow" class="user-usage-row is-system">
          <span class="user-name">{{ systemRow.name }}</span>
          <span class="user-value">{{ systemRow.displayValue }}</span>
        </div>
      </div>

      <footer class="user-popup-footer">
        {{ footnote }}
      </footer>
    </div>
  </Teleport>
</template>

<style scoped>
.memory-switch { display: flex; gap: 4px; }
.memory-switch button {
  flex: 1;
  padding: 4px 0;
  border: 0;
  border-radius: 4px;
  background: transparent;
  color: #a5b7aa;
  font-size: 11px;
  cursor: pointer;
}
.memory-switch button[aria-pressed="true"] { background: #253b2c; color: #85e89d; }
</style>
