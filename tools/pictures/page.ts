// Draws one still picture of every exercise with the web player of the 3D project. See make.mjs.
import { ExercisePlayer } from 'player'

const canvas = document.getElementById('c') as HTMLCanvasElement
const player = new ExercisePlayer(canvas, { data: '/data', accent: 0xee6a54 })
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const p = player as any

/** The moment that is furthest from the start, cut to what is visible, at most `size` pixels. */
async function picture(id: string, shares: number[], size: number) {
  await player.load(id, 'male', shares)
  player.pause()
  p.resize()
  const { skin } = p.loaded
  skin.pose(0, { good: 1 })
  const start = skin.points.slice()
  let [most, frame] = [-1, 0]
  for (let k = 1; k < 24; k++) {
    const f = Math.round((k * player.frames) / 24)
    skin.pose(f, { good: 1 })
    let sum = 0
    for (let n = 0; n < start.length; n += 90) sum += Math.hypot(start[n] - skin.points[n], start[n + 1] - skin.points[n + 1], start[n + 2] - skin.points[n + 2])
    if (sum > most) [most, frame] = [sum, f]
  }
  player.seek(frame)
  const camera = skin.clip.header.camera
  const { width, height } = canvas
  let [left, top, right, bottom, cut] = [0, 0, 0, 0, true]
  // Some machines are larger than the camera of their exercise, so step back until nothing touches the edge.
  for (let back = 1.3; cut && back < 4; back *= 1.3) {
    p.look(p.view({ ...camera, height: camera.height * back, width: camera.width * back }))
    p.renderer.render(p.scene, p.camera)
    const copy = new OffscreenCanvas(width, height).getContext('2d')!
    copy.drawImage(canvas, 0, 0)
    const { data } = copy.getImageData(0, 0, width, height)
    ;[left, top, right, bottom] = [width, height, 0, 0]
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      if (data[4 * (y * width + x) + 3] < 12) continue
      left = Math.min(left, x); right = Math.max(right, x + 1); top = Math.min(top, y); bottom = Math.max(bottom, y + 1)
    }
    cut = !left || !top || right === width || bottom === height
  }
  const scale = Math.min(1, size / Math.max(right - left, bottom - top))
  const small = document.createElement('canvas')
  small.width = Math.round((right - left) * scale)
  small.height = Math.round((bottom - top) * scale)
  const context = small.getContext('2d')!
  context.imageSmoothingQuality = 'high'
  context.drawImage(canvas, left, top, right - left, bottom - top, 0, 0, small.width, small.height)
  return { url: small.toDataURL('image/webp', 0.82), cut }
}
Object.assign(window, { picture })
