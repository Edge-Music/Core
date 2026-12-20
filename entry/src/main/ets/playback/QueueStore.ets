import { fileIo as fs } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { DeviceSession } from '../account/DeviceSession'
import { Playback, Transport } from './Transport'
import { cursorFor, decodeSnapshot, snapshotFor } from './Snapshot'

export async function replaceFile(path: string, data: string): Promise<void> {
  const temp = path + '.tmp'
  try {
    const file = await fs.open(temp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
    try {
      const bytes = new util.TextEncoder().encodeInto(data)
      if (await fs.write(file.fd, bytes.buffer) !== bytes.byteLength) { throw new Error() }
      await fs.fsync(file.fd)
    } finally {
      await fs.close(file)
    }
    await fs.rename(temp, path)
  } catch {
    try { await fs.unlink(temp) } catch {}
    throw new Error('atomic_write')
  }
}

export async function readFile(path: string): Promise<string> {
  try {
    return await fs.access(path) ? await fs.readText(path) : ''
  } catch {
    throw new Error('file_read')
  }
}

export class QueueStore {
  private readonly path: string
  private readonly cursorPath: string
  private readonly transport: Transport
  private readonly report: (failed: boolean) => void
  private writes: Promise<void> = Promise.resolve()
  private key: string = ''
  private revision: number = -1
  private last?: Playback
  private savedAt = 0
  private cancelled = false

  constructor(directory: string, transport: Transport, report: (failed: boolean) => void) {
    this.path = directory + '/queue-v1.json'
    this.cursorPath = directory + '/queue-position-v1.json'
    this.transport = transport
    this.report = report
  }

  cancelRestore(): void {
    this.cancelled = true
  }

  async restore(validOwner?: (provider: string, owner: string) => boolean): Promise<void> {
    try {
      const saved = decodeSnapshot(await readFile(this.path), await readFile(this.cursorPath))
      if (!saved || this.last || this.cancelled) { return }
      for (const provider of ['netease', 'omsp']) {
        const matching = saved.tracks.filter(track => track.provider === provider)
        if (matching.length === 0) { continue }
        if (validOwner) {
          if (!matching.every(track => validOwner(provider, track.owner))) { return }
          continue
        }
        const session = await new DeviceSession(provider).read()
        if (!session || matching.some(track => track.owner !== (session.scope ?? session.user.id))) { return }
      }
      if (this.last || this.cancelled) { return }
      this.key = saved.cursor.key
      this.revision = this.transport.queueRevision
      this.transport.restore(saved.tracks, saved.cursor.index, saved.cursor.mode, saved.cursor.position, saved.order, saved.radio)
    } catch {
      this.report(true)
    }
  }

  update(value: Playback, force: boolean = false): void {
    const now = Date.now()
    const previous = this.last
    const changed = this.transport.queueRevision !== this.revision
    if (!force && !changed && previous && previous.phase === value.phase && previous.mode === value.mode &&
      previous.index === value.index && now - this.savedAt < 15000) { return }
    this.last = value
    this.savedAt = now
    this.revision = this.transport.queueRevision
    if (!value.track) {
      this.key = ''
      this.writes = this.writes.then(async () => {
        await replaceFile(this.path, '')
        await replaceFile(this.cursorPath, '')
        this.report(false)
      }).catch(() => { this.report(true) })
      return
    }
    const full = changed || !this.key
    if (full) { this.key = util.generateRandomUUID() }
    const cursor = cursorFor(this.key, value)
    const radio = this.transport.radioMode
    const tracks = full ? this.transport.entries() : []
    const order = full ? this.transport.shuffleOrder() : []
    this.writes = this.writes.then(async () => {
      if (full) {
        await replaceFile(this.path, JSON.stringify(snapshotFor(cursor, tracks, order, radio)))
      } else {
        await replaceFile(this.cursorPath, JSON.stringify(cursor))
      }
      if (this.revision !== -1) { this.report(false) }
    }).catch(() => {
      if (this.key === cursor.key) { this.revision = -1 }
      this.report(true)
    })
  }

  flush(value: Playback): Promise<void> {
    if (this.last) { this.update(value, true) }
    return this.writes
  }
}
