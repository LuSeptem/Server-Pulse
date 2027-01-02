import { expect, test } from '@playwright/test'

test('capsule, keyboard toggle, edge dwell and tray restore', async ({ page }) => {
  await page.addInitScript(() => {
    const callbacks: Function[] = []
    const events: Record<string, number> = {}
    let visible = true
    const workArea = { position: { x: 0, y: 0 }, size: { width: 1920, height: 1080 } }
    const monitor = { ...workArea, workArea, scaleFactor: 1 }
    Object.assign(window, {
      fire: (event: string) => callbacks[events[event]]({ payload: null }),
      monitorVisible: () => visible,
      __TAURI_INTERNALS__: {
        metadata: { currentWindow: { label: 'main' } },
        transformCallback(callback: Function) { return callbacks.push(callback) - 1 },
        invoke: async (cmd: string, args: any) => {
          switch (cmd) {
            case 'plugin:event|listen': return events[args.event] = args.handler
            case 'plugin:window|available_monitors': return [monitor]
            case 'plugin:window|outer_position': return { x: 88, y: 80 }
            case 'plugin:window|inner_position': return { x: 100, y: 80 }
            case 'plugin:window|inner_size': return { width: 440, height: 620 }
            case 'plugin:window|is_visible': return visible
            case 'plugin:window|hide': visible = false; break
            case 'plugin:window|show': visible = true; break
            case 'list_servers': return []
          }
        },
      },
    })
  })
  await page.goto('/')
  const capsule = page.locator('.capsule')
  const panel = page.locator('.widget-window')
  const handle = page.locator('.edge-handle')
  const toggle = () => page.evaluate(() => (window as any).fire('monitor-toggle'))
  await expect(capsule).toContainText('空闲 GPU')
  await capsule.hover()
  await page.waitForTimeout(450)
  await expect(capsule).toBeVisible()
  await toggle()
  await expect(panel).toBeVisible()
  await toggle()
  await capsule.locator('button').click()
  await page.locator('.edge-btn').click()
  await page.getByText('贴边隐藏').click()
  await page.keyboard.press('Escape')
  await expect(handle).toBeVisible()
  await page.addStyleTag({ content: '.edge-handle { width: 4px; height: 80px }' })
  await handle.hover()
  await page.waitForTimeout(100)
  await page.mouse.move(200, 200)
  await page.waitForTimeout(400)
  await expect(handle).toBeVisible()
  await handle.hover()
  await expect(panel).toBeVisible()
  await page.locator('.edge-btn').click()
  await page.getByText('仅系统托盘').click()
  await page.keyboard.press('Escape')
  const visible = () => page.evaluate(() => (window as any).monitorVisible())
  await expect.poll(visible).toBe(false)
  await page.evaluate(() => (window as any).fire('monitor-show'))
  await expect.poll(visible).toBe(true)
  await expect(panel).toBeVisible()
  await expect.poll(() => page.evaluate(() => localStorage.getItem('monitor.mode'))).toBe('tray')
})
