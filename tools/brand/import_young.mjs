/** Import the outlined SoYoung and Harness lettering from the official desktop lockup for Android.
 * Run with node tools/brand/import_young.mjs [path-to-young-harness].
 * Using the desktop contours avoids distributing a font or relying on an Android fallback.
 */
import { readFileSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
const source = resolve(process.argv[2] ?? join(root, '../young-harness'))
const drawable = join(root, 'app/src/main/res/drawable')
const desktop = readFileSync(join(source, 'branding/soyoung/logo-light.svg'), 'utf8')
const glyph = desktop.match(/<path (?:id="soyoung" )?transform="[^"]+" d="([^"]+)" fill="([^"]+)" stroke="[^"]+" stroke-width="([^"]+)"/)
const contours = glyph?.[1].split(/(?=M)/u)
if (contours?.length !== 10 || !contours[0].startsWith('M84.197 ') || !contours[3].startsWith('M99.758 ') || !contours[9].startsWith('M140.522 ')) {
  throw new Error('Desktop lettering changed. Recheck the glyph boundaries and visible bounds.')
}
// Keep holes with their outer contour, and draw each letter separately.
const word = [contours[0], contours[1] + contours[2], contours[3], contours[4] + contours[5],
  contours[6], contours[7], contours[8] + contours[9]]
// Keep desktop spacing in the two stencils flanking the native badge background.
const badge = desktop.match(/<g id="harness-badge" transform="translate\(-18 0\)">([\s\S]*?)<\/g>/)?.[1]
const letters = [...(badge ?? '').matchAll(/<path d="([^"]+)"/g)]
if (letters.length !== 7 || !desktop.includes('translate(28.5 4.6) scale(1.013) translate(-73.67675 -7.42475)')) {
  throw new Error('Recheck the mark, wordmark and badge positions in the desktop SVG.')
}

// Round absolute coordinates before forming relative deltas so errors never accumulate.
// One grid step is about 0.002 dp at the intended size. The input uses absolute commands.
const grid = 500
function compactPath(data) {
  let x = 0, y = 0
  const counts = { M: 2, L: 2, H: 1, V: 1, Q: 4, C: 6, Z: 0 }
  return data.replace(/([A-Za-z])([^A-Za-z]*)/g, (_, cmd, args) => {
    const points = args.trim() ? args.trim().split(/\s+/).map(v => Math.round(Number(v) * grid)) : []
    if (points.length !== counts[cmd] || !points.every(Number.isFinite)) throw new Error('Unsupported path command ' + cmd)
    if (cmd === 'Z') return 'Z'
    const values = cmd === 'M' ? points : points.map((v, i) => v - (cmd === 'V' || i % 2 ? y : x))
    if (cmd !== 'V') x = points.at(cmd === 'H' ? -1 : -2)
    if (cmd !== 'H') y = points.at(-1)
    return (cmd === 'M' ? 'M' : cmd.toLowerCase()) + values.join(' ').replaceAll(' -', '-')
  })
}

function writeStencil(file, width, height, scale, x, y, paths, strokeWidth) {
  const vector = [
    '<?xml version="1.0" encoding="utf-8"?>',
    '<!-- Generated from the desktop lockup by tools/brand/import_young.mjs. -->',
    '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
    '    android:width="' + width + 'dp" android:height="' + height + 'dp"',
    '    android:viewportWidth="' + (width * grid / scale).toFixed(6) + '" android:viewportHeight="' + (height * grid / scale).toFixed(6) + '">',
    '    <group android:translateX="' + (x * grid).toFixed(6) + '" android:translateY="' + (y * grid).toFixed(6) + '">',
    ...paths.flatMap(path => [
      '        <path android:fillColor="#000000" android:strokeColor="#000000"',
      '            android:strokeWidth="' + strokeWidth * grid + '" android:pathData="' + compactPath(path) + '" />',
    ]),
    '    </group>',
    '</vector>',
    '',
  ].join('\n')
  writeFileSync(join(drawable, file), vector)
}
writeStencil('soyoung_letters.xml', 87.348, 24, 1.013, 4.5 / 1.013 - 73.67675, 4.6 / 1.013 - 7.42475, word, Number(glyph[3]))
writeStencil('harness_letters.xml', 52, 14, 1, -129.348, -5.5, letters.map(match => match[1]), 0)
