import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { resolve, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const assetsRoot = resolve(root, 'SleepHealth/Assets.xcassets')
const iconSetDir = resolve(assetsRoot, 'AppIcon.appiconset')
const accentDir = resolve(assetsRoot, 'AccentColor.colorset')

function readJson(path) {
  return JSON.parse(readFileSync(path, 'utf8'))
}

function parsePngHeader(path) {
  const buf = readFileSync(path)
  const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
  assert.ok(buf.length >= 26 && buf.subarray(0, 8).equals(sig), `Invalid PNG signature: ${path}`)
  assert.equal(buf.subarray(12, 16).toString('ascii'), 'IHDR', `Missing IHDR chunk: ${path}`)
  return {
    width: buf.readUInt32BE(16),
    height: buf.readUInt32BE(20),
    bitDepth: buf.readUInt8(24),
    colorType: buf.readUInt8(25),
  }
}

// 1. Validate root Assets.xcassets manifest
const rootCatalog = readJson(resolve(assetsRoot, 'Contents.json'))
assert.equal(rootCatalog?.info?.version, 1)

// 2. Validate AppIcon.appiconset manifest & PNG specs
const iconCatalog = readJson(resolve(iconSetDir, 'Contents.json'))
assert.equal(iconCatalog?.info?.version, 1)
assert.equal(iconCatalog?.images?.length, 3, 'Expected Any, Dark, and Tinted icon entries')

const byMode = new Map()
for (const entry of iconCatalog.images) {
  assert.equal(entry.idiom, 'universal')
  assert.equal(entry.platform, 'ios')
  assert.equal(entry.size, '1024x1024')
  assert.ok(entry.filename, 'Every icon slot must reference a filename')
  const luminosity = entry.appearances?.find(a => a.appearance === 'luminosity')?.value ?? 'any'
  byMode.set(luminosity, entry.filename)
}

assert.ok(byMode.has('any'), 'Missing default (Any) AppIcon slot')
assert.ok(byMode.has('dark'), 'Missing Dark AppIcon slot')
assert.ok(byMode.has('tinted'), 'Missing Tinted AppIcon slot')

const lightPng = parsePngHeader(resolve(iconSetDir, byMode.get('any')))
assert.deepEqual(lightPng, { width: 1024, height: 1024, bitDepth: 8, colorType: 2 },
  'Default AppIcon must be 1024x1024 opaque 8-bit RGB PNG (no alpha channel)')

const darkPng = parsePngHeader(resolve(iconSetDir, byMode.get('dark')))
assert.deepEqual(darkPng, { width: 1024, height: 1024, bitDepth: 8, colorType: 6 },
  'Dark AppIcon must be 1024x1024 8-bit RGBA PNG (transparent background)')

const tintedPng = parsePngHeader(resolve(iconSetDir, byMode.get('tinted')))
assert.equal(tintedPng.width, 1024)
assert.equal(tintedPng.height, 1024)
assert.equal(tintedPng.bitDepth, 8)
assert.ok(tintedPng.colorType === 0 || tintedPng.colorType === 2,
  'Tinted AppIcon must be opaque grayscale/RGB PNG (no alpha channel)')

// 3. Validate AccentColor.colorset manifest
const accentCatalog = readJson(resolve(accentDir, 'Contents.json'))
assert.equal(accentCatalog?.colors?.length, 2, 'AccentColor must define Light and Dark variants')

// 4. Validate Xcode project build settings wiring (Debug + Release)
const pbxproj = readFileSync(resolve(root, 'SleepHealth.xcodeproj/project.pbxproj'), 'utf8')
const appIconMatches = pbxproj.match(/ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;/g) ?? []
assert.equal(appIconMatches.length, 2, 'Expected ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon in Debug and Release')
const accentMatches = pbxproj.match(/ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;/g) ?? []
assert.equal(accentMatches.length, 2, 'Expected ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor in Debug and Release')

console.log('AppIcon and AccentColor asset catalog checks passed (Any/Dark/Tinted 1024x1024).')
