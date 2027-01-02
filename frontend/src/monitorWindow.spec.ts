import { describe, expect, it } from 'vitest'
import { gpuSummary, handle, isIdle, nearest } from './monitorWindow'
import type { GpuMetric, MetricSnapshot } from './types'

const gpu = {
  utilization: 4, memoryUsedMib: 511, userMemoryStatus: 'ok', userMemory: [], unmappedProcesses: 0,
} as unknown as GpuMetric

describe('capsule', () => {
  it('excludes busy, occupied and unknown cards', () => {
    expect(isIdle(gpu)).toBe(true)
    for (const change of [{ utilization: 5 }, { memoryUsedMib: 512 }, { utilization: null },
      { memoryUsedMib: null }, { userMemoryStatus: 'partial' }, { unmappedProcesses: 1 },
      { userMemory: [{ name: 'job' }] }]) {
      expect(isIdle({ ...gpu, ...change } as GpuMetric)).toBe(false)
    }
  })

  it('ignores offline, unmonitored and missing snapshots', () => {
    const snapshot = { gpus: [gpu, { ...gpu, utilization: 99 }] } as MetricSnapshot
    expect(gpuSummary([{ id: 'a' }, { id: 'b' }, { id: 'c' }],
      { a: 'online', b: 'offline', c: 'online', d: 'online' },
      { a: snapshot, b: snapshot, d: snapshot })).toEqual({ idle: 1, total: 2 })
  })
})

describe('edge hit area on a secondary monitor', () => {
  const area = { x: -1920, y: 40, width: 1920, height: 1040 }
  const panel = { x: -441, y: 100, width: 440, height: 620 }
  it('keeps a four-pixel handle inside the selected work area', () => {
    expect(nearest(panel, area)).toEqual({ side: 'right', distance: 1 })
    expect(handle(panel, area, 'right', 1)).toEqual({ x: -4, y: 370, width: 4, height: 80 })
    expect(handle(panel, area, 'left', 1)).toEqual({ x: -1920, y: 370, width: 4, height: 80 })
    expect(handle(panel, area, 'top', 1.5)).toEqual({ x: -281, y: 40, width: 120, height: 4 })
  })
})
