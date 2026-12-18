import { execFileSync } from 'node:child_process'
import { join } from 'node:path'
import { mkdir } from 'node:fs/promises'

// Sample the site's own animation at exact frame times, without controls or captions.
export async function footage(page, work, path) {
  const frames = join(work, 'frames')
  await mkdir(frames)
  await page.setViewportSize({ width: 960, height: 540 })
  const slider = page.getByRole('slider', { name: 'VM animation' })
  await page.addStyleTag({
    content: `
    body * { visibility:hidden }
    #layout [data-slot="slider-thumb"] {visibility:visible;opacity:0}
    #app .hero-art {container-type:normal}
    #layout .figure {position:fixed;inset:40px auto auto 125px;width:710px}
    #layout svg.map, #layout svg.map * {visibility:visible}
    #layout .captions { display:none }
  `,
  })
  await slider.press('Home')
  // Drive the same reversible timeline as a visitor with the keyboard.
  let position = 0
  for (let frame = 0; frame < 180; frame++) {
    const target = Math.min(200, Math.max(0, Math.round(((frame - 10) * 200) / 132)))
    while (position < target) {
      await slider.press('ArrowRight')
      position++
    }
    if (Number(await slider.getAttribute('aria-valuenow')) !== target)
      throw Error('Unexpected VM animation position')
    await page.screenshot({ path: join(frames, frame + '.png') })
  }
  execFileSync('ffmpeg', [
    '-loglevel',
    'error',
    '-y',
    '-framerate',
    '30',
    '-i',
    join(frames, '%d.png'),
    '-an',
    '-c:v',
    'libx264',
    '-crf',
    '15',
    '-pix_fmt',
    'yuv420p',
    '-movflags',
    '+faststart',
    path,
  ])
}
