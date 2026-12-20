import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { taskpool } from '@kit.ArkTS'
import { bindKey, migratedId } from '../music/AccountDigest'
import { inspectLibrary, LegacyLibrary } from './LegacyLibrary'

@Concurrent
function inspectDevice(context: common.Context): LegacyLibrary {
  let values: Record<string, Object>
  try {
    const store = preferences.getPreferencesSync(context, { name: 'SP_HARMONY_UTILS_PREFERENCES' })
    values = store.getAllSync() as Record<string, Object>
  } catch {
    throw new Error('legacy_read')
  }
  let audio: Record<string, Object> | undefined
  try {
    audio = preferences.getPreferencesSync(context, { name: 'song_downloads' }).getAllSync() as Record<string, Object>
  } catch {
    // The independent download index must not block recovery of the main library.
  }
  const result = inspectLibrary(values, {
    account: (endpoint: string, uid: string) => bindKey('omsp', endpoint, uid),
    playlist: (id: string) => migratedId(id)
  }, audio)
  if (!audio) { result.summary.downloadError = true }
  return result
}

export async function inspectDeviceLibrary(context: common.Context): Promise<LegacyLibrary> {
  try {
    return await taskpool.execute(inspectDevice, context) as LegacyLibrary
  } catch {
    throw new Error('legacy_inspect')
  }
}
