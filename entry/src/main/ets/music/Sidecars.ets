import { image } from '@kit.ImageKit'
import { media } from '@kit.MediaKit'
import { picker, fileIo as fs } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { util } from '@kit.ArkTS'
import { LyricText, buildLyrics } from './Lyrics'
import { replaceFile, readFile } from '../playback/QueueStore'
import { thumbnail } from '../system/CardCover'

export class MediaExtras {
  art?: ArrayBuffer
  words?: LyricText
}

export function cleanLyrics(input: LyricText): LyricText {
  const result: LyricText = {}
  if (typeof input.normal === 'string') { result.normal = input.normal }
  if (typeof input.wordforword === 'string') { result.wordforword = input.wordforword }
  if (typeof input.wordTranslation === 'string') { result.wordTranslation = input.wordTranslation }
  if (typeof input.wordTransliteration === 'string') { result.wordTransliteration = input.wordTransliteration }
  if (typeof input.translation === 'string') { result.translation = input.translation }
  if (typeof input.transliteration === 'string') { result.transliteration = input.transliteration }
  if (JSON.stringify(result).length > 524288 || !buildLyrics(result).length) { throw new Error() }
  return result
}

export async function readWords(base: string): Promise<LyricText> {
  const value = await readFile(base + '.lyrics')
  if (!value) { return {} }
  if (value.length > 524288) { throw new Error() }
  return cleanLyrics(JSON.parse(value) as LyricText)
}

export async function readLrc(path: string): Promise<LyricText> {
  try {
    const file = await fs.open(path, fs.OpenMode.READ_ONLY)
    try {
      const size = (await fs.stat(file.fd)).size
      if (!size || size > 524288) { throw new Error() }
      const bytes = new ArrayBuffer(size)
      if (await fs.read(file.fd, bytes) !== size) { throw new Error() }
      const normal = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(bytes)).replace(/^\uFEFF/, '')
      return cleanLyrics({ normal })
    } finally { await fs.close(file) }
  } catch {
    throw new Error('lyrics_read')
  }
}

export async function pickWords(context: common.Context): Promise<LyricText | undefined> {
  const options = new picker.DocumentSelectOptions()
  options.maxSelectNumber = 1
  options.fileSuffixFilters = ['.lrc']
  const paths = await new picker.DocumentViewPicker(context).select(options)
  return paths.length ? readLrc(paths[0]) : undefined
}

export async function embedded(extractor: media.AVMetadataExtractor): Promise<ArrayBuffer> {
  try {
    const map = await extractor.fetchAlbumCover()
    try {
      const info = await map.getImageInfo()
      const ratio = Math.min(1, 480 / Math.max(info.size.width, info.size.height))
      if (ratio < 1) { await map.scale(ratio, ratio) }
      const packer = image.createImagePacker()
      try { return await packer.packToData(map, { format: 'image/jpeg', quality: 85 }) }
      finally { await packer.release() }
    } finally { await map.release() }
  } catch {
    throw new Error('embedded_cover')
  }
}

export async function coverBytes(url: string): Promise<ArrayBuffer | undefined> {
  const address = url.replace(/^http:\/\/([a-z0-9.-]+\.music\.126\.net)\//i, 'https://$1/')
  if (!address.startsWith('https://')) { return undefined }
  try {
    const bytes = await thumbnail(address)
    return bytes?.byteLength ? bytes : undefined
  } catch { return undefined }
}

export async function saveExtras(base: string, extras: MediaExtras, cover: string): Promise<boolean> {
  if (extras.words) {
    try { await replaceFile(base + '.lyrics', JSON.stringify(cleanLyrics(extras.words))) } catch {}
  }
  try {
    const bytes = extras.art ?? await coverBytes(cover)
    if (!bytes || !bytes.byteLength) { return false }
    const file = await fs.open(base + '.jpg', fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
    try {
      if (await fs.write(file.fd, bytes) !== bytes.byteLength) { throw new Error() }
      await fs.fsync(file.fd)
    } finally { await fs.close(file) }
    return true
  } catch {
    try { await fs.unlink(base + '.jpg') } catch {}
    return false
  }
}
