import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { invoke } from '@tauri-apps/api/core'
import type { UnlistenFn } from '@tauri-apps/api/event'
import {
  availableMonitors, currentMonitor, cursorPosition, getCurrentWindow,
  PhysicalPosition, PhysicalSize, LogicalSize, type Monitor,
} from '@tauri-apps/api/window'
import { dock, fit, handle, nearest, type Rect } from '../monitorWindow'
import { useMonitorStore } from '../stores/monitor'

type Mode = 'capsule' | 'edge' | 'tray'
const areaOf = ({ workArea: { position, size } }: Monitor): Rect =>
  ({ x: position.x, y: position.y, width: size.width, height: size.height })
const save = (key: string, r: Rect) => localStorage.setItem(key, JSON.stringify(r))
function read(key: string): Rect | undefined {
  try {
    const r = JSON.parse(localStorage.getItem(key) ?? 'null')
    if (r && [r.x, r.y, r.width, r.height].every(Number.isFinite) && r.width > 0 && r.height > 0) return r
  } catch { /* Discard invalid saved geometry. */ }
}

export function useMonitorWindow(blocked: () => boolean) {
  const store = useMonitorStore()
  const saved = localStorage.getItem('monitor.mode')
  const mode = ref<Mode>(saved === 'edge' || saved === 'tray' ? saved : 'capsule')
  const compact = ref(false)
  const menu = ref(false)
  const key = ref(localStorage.getItem('monitor.key') ?? 'S')
  const failed = ref(false)
  const windows = navigator.userAgent.includes('Windows')
  const edge = computed(() => compact.value && mode.value === 'edge')
  const stops: UnlistenFn[] = []
  let win: ReturnType<typeof getCurrentWindow>
  let full = read('monitor.panel')
  let mini = read('monitor.capsule')
  let changing = false
  let waitForPanelExit = false
  let retract: ReturnType<typeof setTimeout>
  let reveal: ReturnType<typeof setTimeout>
  let moved: ReturnType<typeof setTimeout>

  async function register() {
    if (!windows) return
    localStorage.setItem('monitor.key', key.value)
    failed.value = false
    try {
      await invoke('configure_shortcut', { key: key.value })
    } catch { failed.value = true }
  }

  async function bounds() {
    // Tauri setSize takes client dimensions. Saving outerSize accumulates the
    // invisible Windows frame every time the monitor is expanded.
    const [p, s] = await Promise.all([win.innerPosition(), win.innerSize()])
    return { x: p.x, y: p.y, width: s.width, height: s.height }
  }

  async function place(rect: Rect) {
    const [outer, inner] = await Promise.all([win.outerPosition(), win.innerPosition()])
    await win.setPosition(new PhysicalPosition(rect.x + outer.x - inner.x, rect.y + outer.y - inner.y))
  }

  async function monitorFor(rect: Rect) {
    const monitors = await availableMonitors()
    const target = monitors.find(m => {
      const a = areaOf(m)
      const x = rect.x + rect.width / 2
      const y = rect.y + rect.height / 2
      return x >= a.x && x < a.x + a.width && y >= a.y && y < a.y + a.height
    }) ?? await currentMonitor() ?? monitors[0]
    return { area: areaOf(target), scale: target.scaleFactor }
  }

  function remember(r: Rect) {
    if (!compact.value) {
      full = r
      save('monitor.panel', r)
    } else if (!edge.value) {
      mini = r
      save('monitor.capsule', r)
    }
  }

  async function display(small: boolean, source: 'panel' | 'startup' | 'restore' = 'panel') {
    if (!win || changing || (small && store.hostKeyChallenge)) return
    const startup = source === 'startup'
    changing = true
    // A tray or keyboard restore can leave the pointer on another display.
    waitForPanelExit = source === 'restore' && !small && mode.value === 'edge'
    menu.value = false
    clearTimeout(retract)
    clearTimeout(reveal)
    clearTimeout(moved)
    try {
      const previous = await bounds()
      if (!startup) remember(previous)
      full ??= previous
      if (small && mode.value === 'tray') {
        await win.hide()
        return
      }

      const capsule = small && mode.value === 'capsule'
      // Read the live capsule bounds before resizing, even if its move event
      // hasn't been saved yet. Keep its anchor when the panel must shift inward.
      const anchor = capsule ? mini ?? full : compact.value && !edge.value ? previous : full
      const { area, scale } = await monitorFor(anchor)
      let rect = fit({
        x: anchor.x, y: anchor.y,
        width: Math.min(area.width, Math.max(full.width, Math.ceil(320 * scale))),
        height: Math.min(area.height, Math.max(full.height, Math.ceil(300 * scale))),
      }, area)
      if (capsule) {
        rect = fit({ ...anchor, width: Math.round(212 * scale), height: Math.round(36 * scale) }, area)
      } else if (small) {
        const { side } = nearest(anchor, area)
        full = dock(rect, area, side)
        save('monitor.panel', full)
        rect = handle(full, area, side, scale)
      }
      compact.value = small
      await win.setMinSize(small ? null : new LogicalSize(320, 300))
      await win.setResizable(!small)
      await place(rect)
      await win.setSize(new PhysicalSize(rect.width, rect.height))
      if (startup || !await win.isVisible()) await win.show()
      if (!small && !startup) await win.setFocus()
      if (!edge.value) remember(rect)
    } catch (error) {
      console.error('Monitor layout failed', error)
      compact.value = false
      await win.setResizable(true)
      await win.setMinSize(new LogicalSize(320, 300))
      await win.setSize(new LogicalSize(440, 620))
      await win.show()
    } finally {
      changing = false
      if (compact.value && store.hostKeyChallenge) void display(false)
      else if (!compact.value && mode.value === 'edge') scheduleHide()
    }
  }

  function scheduleHide() {
    clearTimeout(retract)
    if (!win || compact.value || mode.value !== 'edge' || changing || waitForPanelExit) return
    retract = setTimeout(async () => {
      if (compact.value || changing || mode.value !== 'edge' || !await win.isVisible()) return
      const r = await bounds()
      const { area, scale } = await monitorFor(r)
      if (nearest(r, area).distance > 12 * scale) return
      if (blocked() || menu.value || await invoke('mouse_pressed')) return scheduleHide()
      const p = await cursorPosition()
      if (p.x < r.x || p.y < r.y || p.x >= r.x + r.width || p.y >= r.y + r.height) {
        if (!compact.value && mode.value === 'edge' && !waitForPanelExit) void display(true)
      }
    }, 800)
  }

  function cancelReveal() { clearTimeout(reveal) }
  function hover(event: PointerEvent) {
    cancelReveal()
    if (event.buttons) return
    const button = event.currentTarget as HTMLElement
    reveal = setTimeout(async () => {
      if (!await invoke('mouse_pressed') && edge.value && button.matches(':hover')) void display(false)
    }, 350)
  }

  function layoutChanged() {
    clearTimeout(moved)
    if (changing || edge.value) return
    clearTimeout(retract)
    moved = setTimeout(async () => {
      if (changing || edge.value) return
      // Windows may send the last move before the user releases the button.
      // Re-read the final bounds on release instead of saving a partial drag.
      if ((compact.value || mode.value === 'edge') && await invoke('mouse_pressed')) {
        layoutChanged()
        return
      }
      const r = await bounds()
      if (changing || edge.value) return
      if (full && (r.x !== full.x || r.y !== full.y)) waitForPanelExit = false
      if (!compact.value && mode.value !== 'edge') {
        remember(r)
        return
      }
      const { area, scale } = await monitorFor(r)
      if (changing || edge.value) return
      const { side, distance } = nearest(r, area)
      const target = distance <= 12 * scale ? dock(r, area, side) : r
      remember(target)
      if (target.x !== r.x || target.y !== r.y) await place(target)
      scheduleHide()
    }, 180)
  }

  function select(value: Mode) {
    waitForPanelExit = false
    mode.value = value
    localStorage.setItem('monitor.mode', value)
    menu.value = false
    scheduleHide()
  }

  function escape(e: KeyboardEvent) {
    if (e.key !== 'Escape' || e.repeat || compact.value || e.defaultPrevented) return
    if (menu.value) menu.value = false
    else if (!blocked()) void display(true)
  }

  watch(() => store.hostKeyChallenge, challenge => {
    if (challenge) void display(false)
  })

  onMounted(async () => {
    try { win = getCurrentWindow() } catch { return }
    window.addEventListener('keydown', escape)
    stops.push(await win.listen('monitor-show', () => display(false, 'restore')))
    stops.push(await win.listen('monitor-toggle', async () => display(!compact.value && await win.isVisible(), 'restore')))
    stops.push(await win.onMoved(layoutChanged), await win.onResized(layoutChanged))
    stops.push(await win.onFocusChanged(async ({ payload }) => {
      if (!payload && mode.value === 'capsule' && !compact.value && !menu.value && !blocked()
          && await win.isVisible() && !await win.isFocused()) {
        void display(true)
      }
    }))
    await register()
    await display(mode.value === 'capsule' && !store.hostKeyChallenge, 'startup')
  })
  onUnmounted(() => {
    clearTimeout(retract)
    clearTimeout(reveal)
    clearTimeout(moved)
    stops.forEach(stop => stop())
    window.removeEventListener('keydown', escape)
  })
  function leavePanel() {
    if (changing) return
    waitForPanelExit = false
    scheduleHide()
  }

  return { compact, edge, mode, menu, key, failed, windows, select, register,
    display, hover, cancelReveal, leavePanel, cancelHide: () => clearTimeout(retract) }
}
