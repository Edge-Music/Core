import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { fileIo as fs } from '@kit.CoreFileKit'

interface OldSong {
  path: string
  song: OldIdentity
}
interface OldIdentity {
  id: string | number
}

export function oldAudioPath(key: string, value: string, root: string): string {
  try {
    const row = JSON.parse(value) as OldSong
    if (!row.song?.id || !key.startsWith('cache_' + row.song.id + '_') ||
      typeof row.path !== 'string' || !row.path.startsWith(root + '/')) { return '' }
    const name = row.path.slice(root.length + 1)
    return /^[\w.-]+\.(mp3|m4a|aac|flac|wav|ogg|opus|ape|cache)$/i.test(name) ? row.path : ''
  } catch { return '' }
}

export async function legacyCache(context: common.UIAbilityContext, audio: boolean, clear: boolean): Promise<number> {
  try {
    const store = await preferences.getPreferences(context, { name: audio ? 'song_cache' : 'response_cache' })
    const rows = await store.getAll() as Record<string, Object>
    const downloads = new Set<string>()
    if (audio) {
      const library = await preferences.getPreferences(context, { name: 'song_downloads' })
      const saved = await library.getAll() as Record<string, Object>
      for (const key of Object.keys(saved)) {
        try {
          const item = JSON.parse(String(saved[key])) as OldSong
          if (item.path) { downloads.add(item.path) }
        } catch {}
      }
    }
    let count = 0
    for (const key of Object.keys(rows)) {
      if (audio) {
        if (!key.startsWith('cache_')) { continue }
        const path = oldAudioPath(key, String(rows[key]), context.cacheDir)
        if (!path || downloads.has(path)) { continue }
        if (clear && await fs.access(path)) {
          if (!(await fs.lstat(path)).isFile()) { continue }
          await fs.unlink(path)
        }
      } else {
        if (!key.startsWith('_cache_')) { continue }
        if (clear) {
          await store.delete('_exp_' + key)
          await store.delete('_created_' + key)
        }
      }
      if (clear) { await store.delete(key) }
      count++
    }
    if (clear) { await store.flush() }
    return count
  } catch { throw new Error('legacy_cache') }
}
