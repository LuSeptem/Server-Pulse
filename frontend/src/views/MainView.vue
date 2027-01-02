<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue'
import { invoke } from '@tauri-apps/api/core'
import { getCurrentWindow } from '@tauri-apps/api/window'
import { useMonitorStore } from '../stores/monitor'
import { useMonitorWindow } from '../composables/useMonitorWindow'
import { gpuSummary } from '../monitorWindow'
import { useUserUsagePopup } from '../composables/useUserUsagePopup'
import ServerCard from '../components/ServerCard.vue'
import UserUsagePopup from '../components/UserUsagePopup.vue'
import { DISK_ATTRIBUTION_FROZEN } from '../diskAttribution'

const store = useMonitorStore()
const showIntervalMenu = ref(false)
const presets = [1, 2, 3, 5, 10, 30, 60]

const {
  currentTarget,
  isPinned,
  isExpanded,
  popupCoords,
  close: closePopup,
  toggleExpand: togglePopupExpand,
  onPopupMouseEnter,
  onPopupMouseLeave,
} = useUserUsagePopup()

const { compact, edge, mode, menu, key, failed, windows, select, register,
  display, hover, cancelReveal, leavePanel, cancelHide } =
  useMonitorWindow(() => showIntervalMenu.value || isPinned.value || !!store.hostKeyChallenge)
watch(compact, small => {
  if (small) {
    closePopup(true)
    showIntervalMenu.value = false
  }
})
const gpu = computed(() => gpuSummary(store.monitoredServers, store.statuses, store.snapshots))
const modes = { capsule: '迷你状态胶囊', edge: '贴边隐藏', tray: '仅系统托盘' } as const
const shortcut = computed(() => windows && key.value && !failed.value ? 'Alt + Shift + ' + key.value : '')
const hint = computed(() => [
  '在线服务器 ' + store.onlineCount + '/' + store.monitoredServers.length,
  '空闲 GPU ' + gpu.value.idle + '/' + gpu.value.total,
  '仅统计在线服务器，要求无计算进程、利用率 < 5%、已用显存 < 512 MiB，数据不完整不计为空闲。',
  '单击展开 · 拖动左侧手柄移动 · 右键设置', shortcut.value,
  failed.value ? '快捷键注册失败，请在收起设置中换键' : '',
].filter(Boolean).join('\n'))

async function settings() {
  if (compact.value) await display(false)
  menu.value = !menu.value
}

const currentSnapshot = computed(() => {
  if (!currentTarget.value) return undefined
  return store.snapshots[currentTarget.value.serverId]
})

const currentDiskAttribution = computed(() => {
  const target = currentTarget.value
  if (!target || target.kind !== 'disk') return null
  // Frozen: attribution records are never fed to the popup while the
  // per-user disk attribution feature is frozen.
  if (DISK_ATTRIBUTION_FROZEN) return null
  return (
    store.diskAttribution.find(
      (r) => r.serverId === target.serverId && r.mount === target.mount,
    ) ?? null
  )
})

const startDragging = async (event: MouseEvent) => {
  if (event.button !== 0) return
  const target = event.target as HTMLElement | null
  if (!target) return
  if (target.closest('button, input, select, textarea, a, .card-actions, .cadence-dropdown, .no-drag')) {
    return
  }
  try {
    await invoke('drag_window')
  } catch {
    void getCurrentWindow().startDragging().catch(() => undefined)
  }
}

const selectInterval = async (val: number) => {
  showIntervalMenu.value = false
  await store.setIntervalSeconds(val)
}

// --- Disk scan trigger lifecycle -------------------------------------------
// One poll timer per server; each polls scan status every 5s until the remote
// scan reports inactive, then stops itself. Timers are cleared on unmount.
const scanPollTimers = new Map<string, ReturnType<typeof setInterval>>()
const scanErrors = ref<Record<string, string>>({})

function stopScanPolling(serverId: string) {
  const timer = scanPollTimers.get(serverId)
  if (timer !== undefined) {
    clearInterval(timer)
    scanPollTimers.delete(serverId)
  }
}

function startScanPolling(serverId: string) {
  stopScanPolling(serverId)
  // setInterval fires regardless of slow async work; skip ticks while one is
  // still draining so status calls never pile up behind a hung SSH command.
  let pollBusy = false
  const timer = setInterval(() => {
    if (pollBusy) return
    pollBusy = true
    store
      .pollDiskScan(serverId)
      .then((status) => {
        if (!status.active) {
          stopScanPolling(serverId)
        }
      })
      .catch(() => undefined)
      .finally(() => {
        pollBusy = false
      })
  }, 5000)
  scanPollTimers.set(serverId, timer)
}

async function handleScan(serverId: string) {
  // Frozen: the "立即扫描" button is hidden while per-user disk attribution
  // is frozen; this guard keeps any stray emit from launching a scan.
  if (DISK_ATTRIBUTION_FROZEN) return
  try {
    const result = await store.triggerDiskScan(serverId)
    if (result.status === 'failed') {
      scanErrors.value = { ...scanErrors.value, [serverId]: result.detail || 'scan failed' }
      return
    }
    // Successful trigger clears any previous failure and starts polling.
    const nextErrors = { ...scanErrors.value }
    delete nextErrors[serverId]
    scanErrors.value = nextErrors
    // pollDiskScan (not the plain fetch) so an already-finished scan pulls
    // its results immediately instead of waiting for the first timer tick.
    await store.pollDiskScan(serverId).catch(() => undefined)
    startScanPolling(serverId)
  } catch (error) {
    scanErrors.value = {
      ...scanErrors.value,
      [serverId]: error instanceof Error ? error.message : String(error),
    }
  }
}

onUnmounted(() => {
  for (const serverId of [...scanPollTimers.keys()]) {
    stopScanPolling(serverId)
  }
})
</script>

<template>
  <button v-if="edge" class="compact-view edge-handle" aria-label="展开监控"
    @pointerenter="hover" @pointerleave="cancelReveal" @pointerdown="cancelReveal"
    @click="display(false)">
    <span aria-hidden="true" />
  </button>
  <div v-else-if="compact" class="compact-view capsule" :title="hint" @contextmenu.prevent="settings">
    <span class="capsule-grip" @mousedown="startDragging">⠿</span>
    <button aria-label="展开监控" @click="display(false)">
      <i :class="{ warning: failed || store.onlineCount < store.monitoredServers.length || !store.onlineCount }" />
      在线 <strong>{{ store.onlineCount }}/{{ store.monitoredServers.length }}</strong>
      <span>空闲 GPU</span><strong>{{ gpu.idle }}/{{ gpu.total }}</strong>
    </button>
  </div>
  <section v-else class="widget-window"
    @mousedown="startDragging"
    @mouseenter="cancelHide" @mouseleave="leavePanel"
    @click="showIntervalMenu = false; menu = false"
  >
    <aside v-if="menu" class="monitor-options no-drag" @click.stop>
      <b>窗口收起方式</b>
      <button v-for="(label, value) in modes" :key="value" :aria-pressed="mode === value"
        @click="select(value)">{{ label }} <span v-if="mode === value">✓</span></button>
      <label v-if="windows">全局快捷键
        <select v-model="key" @change="register">
          <option value="">关闭</option>
          <option v-for="letter in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'" :key="letter" :value="letter">
            Alt + Shift + {{ letter }}
          </option>
        </select>
      </label>
      <small v-if="failed">快捷键不可用，请改选其他字母。</small>
      <button @click="menu = false; store.hideMain()">隐藏到托盘</button>
    </aside>

    <header class="window-header drag-region" data-tauri-drag-region @mousedown="startDragging">
      <div data-tauri-drag-region>
        <span class="eyebrow" data-tauri-drag-region>SERVER PULSE</span>
        <h1 data-tauri-drag-region>Server monitor</h1>
      </div>
      <div class="header-actions no-drag">
        <button
          class="edge-btn"
          :class="{ active: menu }"
          :title="'窗口收起方式 · ' + modes[mode]"
          aria-label="窗口收起方式"
          @click.stop="settings"
        >
          <svg
            class="edge-btn-icon"
            viewBox="0 0 20 20"
            fill="none"
            xmlns="http://www.w3.org/2000/svg"
          >
            <rect
              x="1.5"
              y="2.5"
              width="17"
              height="15"
              rx="2.5"
              stroke="currentColor"
              stroke-width="1.8"
              stroke-opacity="0.85"
            />
            <path
              d="M14.5 3V17"
              stroke="currentColor"
              stroke-width="2.5"
              stroke-linecap="round"
            />
            <path
              d="M4.5 10H11.5M11.5 10L8.5 7M11.5 10L8.5 13"
              stroke="currentColor"
              stroke-width="1.8"
              stroke-linecap="round"
              stroke-linejoin="round"
            />
          </svg>
        </button>
        <button title="History" @click="store.openWindow('history')">History</button>
        <button title="Manage" @click="store.openWindow('manage')">Manage</button>
        <button :title="'收起 · ' + modes[mode] + ' ' + shortcut" @click="display(true)">—</button>
        <button title="Close" aria-label="Close" @click="store.closeMain()">×</button>
      </div>
    </header>

    <div class="summary-row drag-region" data-tauri-drag-region @mousedown="startDragging">
      <div class="summary-left" data-tauri-drag-region>
        <span data-tauri-drag-region>{{ store.onlineCount }}/{{ store.monitoredServers.length }} online</span>
        <div class="cadence-container" @click.stop>
          <button
            class="cadence-tag"
            :class="{ active: showIntervalMenu }"
            title="Click to directly change monitoring interval"
            @click="showIntervalMenu = !showIntervalMenu"
          >
            <svg
              class="cadence-icon"
              viewBox="0 0 16 16"
              fill="none"
              xmlns="http://www.w3.org/2000/svg"
            >
              <path
                d="M13.5 2.5v3.5h-3.5"
                stroke="currentColor"
                stroke-width="1.8"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
              <path
                d="M2.5 13.5v-3.5h3.5"
                stroke="currentColor"
                stroke-width="1.8"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
              <path
                d="M13.2 6.5A6 6 0 0 0 3.8 4.2L2.5 6"
                stroke="currentColor"
                stroke-width="1.8"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
              <path
                d="M2.8 9.5a6 6 0 0 0 9.4 2.3l1.3-1.8"
                stroke="currentColor"
                stroke-width="1.8"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
            </svg>
            <span>{{ store.intervalSeconds }}s</span>
            <span class="caret">▾</span>
          </button>

          <div v-if="showIntervalMenu" class="cadence-dropdown">
            <div class="cadence-dropdown-title">Cadence / 刷新间隔</div>
            <div class="cadence-options">
              <button
                v-for="p in presets"
                :key="p"
                type="button"
                class="cadence-option"
                :class="{ active: store.intervalSeconds === p }"
                @click="selectInterval(p)"
              >
                {{ p }}s{{ p === 5 ? ' (Default)' : '' }}
              </button>
            </div>
          </div>
        </div>
      </div>
      <span class="muted data-root-label" :title="store.dataRoot">{{ store.dataRoot }}</span>
    </div>

    <section class="server-list">
      <ServerCard
        v-for="server in store.monitoredServers"
        :key="server.id"
        :server="server"
        :snapshot="store.snapshots[server.id]"
        :status="store.statuses[server.id] ?? 'stopped'"
        :error="store.errors[server.id]"
        :disk-attribution="store.diskAttribution.filter((r) => r.serverId === server.id)"
        :disk-scan-status="store.diskScans[server.id]"
        :scan-error="scanErrors[server.id] ?? null"
        @start="store.start(server)"
        @stop="store.stop(server.id)"
        @recheck="store.recheck(server)"
        @scan="handleScan(server.id)"
      />
      <div v-if="store.monitoredServers.length === 0" class="empty-state">
        <p v-if="store.servers.length === 0">No configured SSH servers.</p>
        <p v-else>No servers selected for monitoring.</p>
        <button @click="store.openWindow('manage')">Open Manage</button>
      </div>
    </section>

    <!-- User Resource Usage Breakdown Popup -->
    <UserUsagePopup
      :target="currentTarget"
      :snapshot="currentSnapshot"
      :is-pinned="isPinned"
      :expanded="isExpanded"
      :coords="popupCoords"
      :disk-attribution="currentDiskAttribution"
      @close="closePopup(true)"
      @toggle-expand="togglePopupExpand"
      @mouseenter="onPopupMouseEnter"
      @mouseleave="onPopupMouseLeave"
    />
  </section>
</template>
