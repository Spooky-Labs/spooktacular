import { execFileSync } from 'node:child_process'
import { join } from 'node:path'
import { mkdir } from 'node:fs/promises'

// Sample the site's own animation at exact frame times, without controls or captions.
export async function footage(page, work, path) {
  const frames = join(work, 'frames')
  await mkdir(frames)
  await page.setViewportSize({ width: 960, height: 540 })
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.evaluate(() => {
    const figure = document.querySelector('.figure')
    document.body.replaceChildren(figure)
    figure.replaceChildren(figure.querySelector('svg.map'))
    figure.querySelector('.captions').remove()
    figure.style.cssText = 'width:710px;margin:40px auto 0'
    window.sceneAnimations = figure.getAnimations({ subtree: true })
    for (const a of window.sceneAnimations) a.pause()
  })
  for (let frame = 0; frame < 180; frame++) {
    const count = await page.evaluate(
      (time) => {
        const animations = window.sceneAnimations
        for (const animation of animations) animation.currentTime = time
        return animations.length
      },
      (frame * 1000) / 30,
    )
    if (!count) throw Error('Missing hero animations')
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
