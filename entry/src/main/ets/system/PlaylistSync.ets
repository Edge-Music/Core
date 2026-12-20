import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { distributedKVStore, preferences } from '@kit.ArkData'
import { util } from '@kit.ArkTS'
import { Shelf } from '../music/Shelf'
import { mergeLists, shareLists } from './TransferData'

@ObservedV2
export class PlaylistSync {
  @Trace status: string = ''
  @Trace busy: boolean = false
  private store?: distributedKVStore.SingleKVStore
  private manager?: distributedKVStore.KVManager
  private bundle = ''
  private key = ''
  private closed = false

  async run(context: common.UIAbilityContext, shelf: Shelf, action: string): Promise<void> {
    if (this.busy || this.closed || !shelf.ready || shelf.busy) { return }
    this.busy = true
    this.status = ''
    try {
      const permission = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context,
        ['ohos.permission.DISTRIBUTED_DATASYNC'])
      if (permission.authResults[0] !== 0) { this.status = 'denied'; return }
      if (this.closed) { return }
      if (!this.store) {
        this.bundle = context.applicationInfo.name
        const prefs = preferences.getPreferencesSync(context, { name: 'sync_origin_v1' })
        let origin = prefs.getSync('id', '') as string
        if (!origin) {
          origin = util.generateRandomUUID()
          prefs.putSync('id', origin)
          await prefs.flush()
        }
        this.key = 'lists/' + origin
        this.manager = distributedKVStore.createKVManager({ context, bundleName: this.bundle })
        this.store = await this.manager.getKVStore<distributedKVStore.SingleKVStore>('MusicCollectionsV1', {
          createIfMissing: true, encrypt: true, autoSync: true,
          kvStoreType: distributedKVStore.KVStoreType.SINGLE_VERSION,
          securityLevel: distributedKVStore.SecurityLevel.S2
        })
      }
      if (this.closed) { await this.close(); return }
      if (action === 'publish') {
        const payload = shareLists(shelf)
        if (!payload) { this.status = 'empty'; return }
        await this.store.put(this.key, payload)
        this.status = 'sent'
      } else if (action === 'withdraw') {
        await this.store.delete(this.key)
        this.status = 'removed'
      } else {
        const entries = await this.store.getEntries('lists/')
        if (this.closed) { return }
        const others = entries.filter(entry => entry.key !== this.key && typeof entry.value.value === 'string')
        if (!others.length) { this.status = 'waiting'; return }
        const success = await shelf.mergeIncoming(original => {
          let next = original
          let accepted = false
          for (const item of others) {
            try {
              next = mergeLists(next, item.value.value as string, shelf)
              accepted = true
            } catch {}
          }
          if (!accepted) { throw new Error() }
          return next
        })
        this.status = success ? 'merged' : 'failed'
      }
    } catch { this.status = 'failed' } finally { this.busy = false }
  }

  async close(): Promise<void> {
    this.closed = true
    if (this.store) {
      this.store = undefined
      try { await this.manager?.closeKVStore(this.bundle, 'MusicCollectionsV1') } catch {}
    }
  }
}
