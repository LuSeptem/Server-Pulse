import { expect, test } from '@playwright/test'

test('capsule, keyboard toggle, edge dwell and tray restore', async ({ page }) => {
  await page.addInitScript(() => {
    const callbacks: Function[] = []
    const events: Record<string, number> = {}
    let visible = true
    let pressed = false
    const workArea = { position: { x: 0, y: 0 }, size: { width: 1920, height: 1080 } }
    const monitor = { ...workArea, workArea, scaleFactor: 1 }
    const left = { ...workArea, position: { x: -1920, y: 0 } }
    let pos = { x: 100, y: 80 }
    let size = { width: 440, height: 620 }
    Object.assign(window, {
      dragTo: (x: number) => {
        pressed = true
        pos = { x, y: 150 }
        callbacks[events['tauri://move']]({ payload: pos })
      },
      release: () => { pressed = false },
      moveCapsule: (x: number, y: number) => { pos = { x, y } },
      geometry: () => ({ ...pos, width: size.width, height: size.height }),
      fire: (event: string) => callbacks[events[event]]({ payload: null }),
      monitorVisible: () => visible,
      __TAURI_INTERNALS__: {
        metadata: { currentWindow: { label: 'main' } },
        transformCallback(callback: Function) { return callbacks.push(callback) - 1 },
        invoke: async (cmd: string, args: any) => {
          switch (cmd) {
            case 'mouse_pressed': return pressed
            case 'plugin:event|listen': return events[args.event] = args.handler
            case 'plugin:window|available_monitors': return [monitor, { ...left, workArea: left, scaleFactor: 1 }]
            case 'plugin:window|outer_position': return { x: pos.x - 12, y: pos.y }
            case 'plugin:window|inner_position': return pos
            case 'plugin:window|inner_size': return size
            case 'plugin:window|cursor_position': return { x: 500, y: 500 }
            case 'plugin:window|set_position': {
              const { x, y } = args.value.toPhysical(1)
              pos = { x: x + 12, y }
              break
            }
            case 'plugin:window|set_size': size = args.value.toPhysical(1); break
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
  const geometry = () => page.evaluate(() => (window as any).geometry())
  // Expand immediately, before a debounced move notification could save the position.
  await page.evaluate(() => (window as any).moveCapsule(640, 250))
  await toggle()
  await expect(panel).toBeVisible()
  await expect.poll(geometry).toEqual({ x: 640, y: 250, width: 440, height: 620 })
  const screenshot = await page.screenshot({ omitBackground: true })
  const alpha = await page.evaluate(async png => {
    const image = new Image()
    image.src = 'data:image/png;base64,' + png
    await image.decode()
    const canvas = document.createElement('canvas')
    canvas.width = image.width
    canvas.height = image.height
    const ctx = canvas.getContext('2d')!
    ctx.drawImage(image, 0, 0)
    const right = canvas.width - 1
    const bottom = canvas.height - 1
    return [[0, 0], [right, 0], [0, bottom], [right, bottom], [16, 16]]
      .map(([x, y]) => ctx.getImageData(x, y, 1, 1).data[3])
  }, screenshot.toString('base64'))
  expect(alpha).toEqual([0, 0, 0, 0, 255])
  await toggle()
  await expect(capsule).toBeVisible()
  await page.evaluate(() => (window as any).moveCapsule(-212, 1044))
  await capsule.locator('button').click()
  await expect.poll(geometry).toEqual({ x: -440, y: 460, width: 440, height: 620 })
  await toggle()
  await expect.poll(geometry).toEqual({ x: -212, y: 1044, width: 212, height: 36 })
  await toggle()
  await page.locator('.edge-btn').click()
  await page.getByText('贴边隐藏').click()
  // Pause at the end of the drag. Releasing does not send another move.
  for (const [x, snappedX, gripX] of [[1580, 1480, 1908], [-2020, -1920, -1920]]) {
    await page.evaluate(x => (window as any).dragTo(x), x)
    await page.waitForTimeout(320)
    expect((await geometry()).x).toBe(x)
    await page.evaluate(() => (window as any).release())
    await expect.poll(geometry).toEqual({ x: snappedX, y: 150, width: 440, height: 620 })
    await expect.poll(geometry).toEqual({ x: gripX, y: 419, width: 12, height: 82 })
    await toggle()
    await expect.poll(geometry).toEqual({ x: snappedX, y: 150, width: 440, height: 620 })
  }
  await page.evaluate(() => (window as any).moveCapsule(-440, 460))
  await page.keyboard.press('Escape')
  await expect(handle).toBeVisible()
  await expect.poll(geometry).toEqual({ x: -12, y: 729, width: 12, height: 82 })
  for (const [width, height] of [[82, 12], [12, 82]]) {
    await page.setViewportSize({ width, height })
    await expect.poll(() => handle.locator('span').boundingBox()).toEqual({
      x: 1, y: 1, width: width - 2, height: height - 2,
    })
    await expect(handle).toHaveCSS('background-color', 'rgba(0, 0, 0, 0)')
  }
  await page.setViewportSize({ width: 440, height: 620 })
  await page.addStyleTag({ content: '.edge-handle { width: 12px; height: 82px }' })
  for (const event of ['monitor-show', 'monitor-toggle']) {
    await page.evaluate(name => (window as any).fire(name), event)
    await expect(panel).toBeVisible()
    await page.waitForTimeout(1100)
    await expect(panel).toBeVisible()
    await panel.dispatchEvent('mouseenter')
    await panel.dispatchEvent('mouseleave')
    await expect(handle).toBeVisible()
  }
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
