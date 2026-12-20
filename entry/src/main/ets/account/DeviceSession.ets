import { common } from '@kit.AbilityKit'
import { relationalStore } from '@kit.ArkData'
import { util } from '@kit.ArkTS'
import { Session, SessionStore } from './SignIn'

// Device-only account data. The database is outside the backup allowlist.
// One encrypted row per source slot, with a fresh library scope per successful sign-in.
export class DeviceSession implements SessionStore {
  private static context?: common.Context
  private static opening?: Promise<relationalStore.RdbStore>
  private readonly slot: string

  constructor(provider: string) {
    this.slot = provider
  }

  static attach(context: common.Context): void {
    DeviceSession.context = context.getApplicationContext()
  }

  private static async open(context: common.Context): Promise<relationalStore.RdbStore> {
    let store: relationalStore.RdbStore | undefined = undefined
    try {
      store = await relationalStore.getRdbStore(context, {
        name: 'music_sessions.db', securityLevel: relationalStore.SecurityLevel.S3, encrypt: true
      })
      await store.executeSql('CREATE TABLE IF NOT EXISTS sessions (slot TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)')
      return store
    } catch (error) {
      try { await store?.close() } catch {}
      throw error as Error
    }
  }

  private static async database(): Promise<relationalStore.RdbStore> {
    if (!DeviceSession.context) { throw new Error('session_context') }
    if (!DeviceSession.opening) { DeviceSession.opening = DeviceSession.open(DeviceSession.context) }
    const pending = DeviceSession.opening
    try {
      return await pending
    } catch (error) {
      if (DeviceSession.opening === pending) { DeviceSession.opening = undefined }
      throw error as Error
    }
  }

  async save(session: Session): Promise<void> {
    const db = await DeviceSession.database()
    const stored: Session = { scope: util.generateRandomUUID(), endpoint: session.endpoint,
      user: session.user, credential: session.credential }
    try {
      await db.executeSql('INSERT OR REPLACE INTO sessions (slot, payload) VALUES (?, ?)',
        [this.slot, JSON.stringify(stored)])
    } catch (error) {
      throw error as Error
    }
  }

  async read(): Promise<Session | undefined> {
    const db = await DeviceSession.database()
    let rows: relationalStore.ResultSet | undefined = undefined
    try {
      rows = await db.querySql('SELECT payload FROM sessions WHERE slot = ?', [this.slot])
      if (!rows.goToFirstRow()) { return undefined }
      const session = JSON.parse(rows.getString(0)) as Session
      if (!session.user?.id || !session.user.name || !session.credential || !session.scope) {
        throw new Error('session_invalid')
      }
      return session
    } catch {
      throw new Error('session_read')
    } finally {
      try { rows?.close() } catch {}
    }
  }

  async clear(): Promise<void> {
    const db = await DeviceSession.database()
    try {
      await db.executeSql('DELETE FROM sessions WHERE slot = ?', [this.slot])
    } catch {
      throw new Error('session_clear')
    }
  }
}
