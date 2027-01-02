import type { GpuMetric, MetricSnapshot } from './types'

export function isIdle(gpu: GpuMetric) {
  const { utilization, memoryUsedMib } = gpu
  return gpu.userMemoryStatus === 'ok' && !gpu.userMemory.length && gpu.unmappedProcesses === 0
    && utilization != null && utilization >= 0 && utilization < 5
    && memoryUsedMib != null && memoryUsedMib >= 0 && memoryUsedMib < 512
}

export function gpuSummary(servers: { id: string }[], statuses: Record<string, string>,
                           snapshots: Record<string, MetricSnapshot>) {
  let total = 0
  let idle = 0
  for (const { id } of servers) {
    const snapshot = snapshots[id]
    if (statuses[id] !== 'online' || !snapshot || snapshot.gpuQueryStatus === 'unavailable') continue
    total += snapshot.gpus.length
    idle += snapshot.gpus.filter(isIdle).length
  }
  return { idle, total }
}

export type Rect = { x: number, y: number, width: number, height: number }
export type Side = 'left' | 'right' | 'top'

export function fit(rect: Rect, area: Rect): Rect {
  return {
    ...rect,
    x: Math.max(area.x, Math.min(rect.x, area.x + area.width - rect.width)),
    y: Math.max(area.y, Math.min(rect.y, area.y + area.height - rect.height)),
  }
}

export function nearest(rect: Rect, area: Rect) {
  // A negative gap means the drag passed the edge, which still counts as
  // reaching it. The caller selects the monitor before comparing gaps.
  const distances: Record<Side, number> = {
    left: rect.x - area.x,
    right: area.x + area.width - rect.x - rect.width,
    top: rect.y - area.y,
  }
  const [side, distance] = Object.entries(distances).sort((a, b) => a[1] - b[1])[0]
  return { side: side as Side, distance }
}

export function dock(rect: Rect, area: Rect, side: Side) {
  const r = fit(rect, area)
  if (side === 'top') r.y = area.y
  else r.x = side === 'left' ? area.x : area.x + area.width - rect.width
  return r
}

export function handle(rect: Rect, area: Rect, side: Side, scale: number) {
  // Keep one logical pixel around the painted grip on every side. WebView2
  // can round its viewport up beyond the native client area at fractional DPI.
  const length = Math.round(82 * scale)
  const thickness = Math.round(12 * scale)
  const width = side === 'top' ? length : thickness
  const height = side === 'top' ? thickness : length
  return dock({
    x: Math.round(rect.x + (rect.width - width) / 2),
    y: Math.round(rect.y + (rect.height - height) / 2),
    width, height,
  }, area, side)
}
