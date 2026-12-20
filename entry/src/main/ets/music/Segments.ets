import { fileIo as fs } from '@kit.CoreFileKit'
import { rcp } from '@kit.RemoteCommunicationKit'
import { readFile, replaceFile } from '../playback/QueueStore'

interface Cursor {
  tag: string
  total: number
  offset: number
}

function header(headers: rcp.ResponseHeaders, name: string): string {
  if (!headers) { return '' }
  const key = Object.keys(headers).find(k => k.toLowerCase() === name)
  const value = key ? headers[key] : undefined
  if (Array.isArray(value)) { return value.length === 1 ? value[0].trim() : '' }
  return value?.trim() ?? ''
}

async function erase(path: string): Promise<void> {
  try { await fs.unlink(path) } catch {}
}

export async function clearSegments(base: string): Promise<void> {
  await erase(base + '.resume')
  await erase(base + '.part')
  await erase(base + '.chunk')
}

export async function cursor(base: string): Promise<Cursor | undefined> {
  try {
    const data = JSON.parse(await readFile(base + '.resume')) as Cursor
    if (/^"[^"\r\n]{1,512}"$/.test(data.tag) && Number.isSafeInteger(data.total) &&
      Number.isSafeInteger(data.offset) && data.offset > 0 && data.offset <= data.total &&
      (await fs.stat(base + '.part')).size === data.offset) { return data }
  } catch {}
  return undefined
}

async function append(base: string, size: number): Promise<void> {
  const buffer = new ArrayBuffer(size)
  try {
    const input = await fs.open(base + '.chunk', fs.OpenMode.READ_ONLY)
    try {
      if (await fs.read(input.fd, buffer) !== size) { throw new Error() }
    } finally { await fs.close(input) }
    const file = await fs.open(base + '.part', fs.OpenMode.WRITE_ONLY | fs.OpenMode.APPEND)
    try {
      if (await fs.write(file.fd, buffer) !== size) { throw new Error() }
      await fs.fsync(file.fd)
    } finally { await fs.close(file) }
  } catch {
    throw new Error('segment_append')
  }
}

export async function receive(base: string, url: string, current: () => boolean,
  connect: (session: rcp.Session) => void, progress: (percent: number) => void): Promise<void> {
  let saved = await cursor(base)
  if (!saved) { await clearSegments(base) }
  let full = false
  while (current()) {
    const start = saved?.offset ?? 0
    const total = saved?.total ?? 0
    if (total && start === total) { return }
    const end = Math.min(start + 1048575, total ? total - 1 : Number.MAX_SAFE_INTEGER)
    const headers: rcp.RequestHeaders = { 'accept-encoding': 'identity' }
    if (!full) { headers['range'] = 'bytes=' + start + '-' + end }
    if (saved) { headers['if-range'] = saved.tag }
    let expected = 0
    await erase(base + '.chunk')
    if (!current()) { break }
    try {
      const session = rcp.createSession({ headers, requestConfiguration: {
        transfer: { timeout: { connectMs: 10000, transferMs: 300000 } },
        tracing: { httpEventsHandler: { onDownloadProgress: (length: number, done: number) => {
          if (!current() || length <= 0) { return }
          expected = length
          progress(Math.min(99, Math.floor((start + done) * 100 / (total || length))))
        } } }
      } })
      connect(session)
      try {
        const result = await session.downloadToFile(url, { kind: 'file', file: base + '.chunk' })
        if (!current()) { break }
        const size = (await fs.stat(base + '.chunk')).size
        const length = header(result.headers, 'content-length')
        const encoding = header(result.headers, 'content-encoding')
        if (result.statusCode === 416 && saved) {
          await clearSegments(base)
          saved = undefined
          full = true
          continue
        }
        if (!size || (expected && size !== expected) || (length && size !== Number(length)) ||
          (encoding && encoding !== 'identity')) { throw new Error() }
        if (result.statusCode === 200) {
          await erase(base + '.resume')
          await erase(base + '.part')
          await fs.rename(base + '.chunk', base + '.part')
          return
        }
        const range = /^bytes (\d+)-(\d+)\/(\d+)$/i.exec(header(result.headers, 'content-range'))
        if (full || result.statusCode !== 206 || !range || Number(range[1]) !== start ||
          Number(range[2]) !== start + size - 1 || Number(range[2]) > end) { throw new Error() }
        const count = Number(range[3])
        const tag = header(result.headers, 'etag')
        if (!Number.isSafeInteger(count) || count < start + size) { throw new Error() }
        if (!start && size === count) {
          await fs.rename(base + '.chunk', base + '.part')
          return
        }
        if (!/^"[^"\r\n]{1,512}"$/.test(tag) || (saved && (tag !== saved.tag || count !== total))) {
          await clearSegments(base)
          saved = undefined
          full = true
          continue
        }
        if (!start) { await fs.rename(base + '.chunk', base + '.part') } else { await append(base, size) }
        saved = { tag, total: count, offset: start + size }
        await replaceFile(base + '.resume', JSON.stringify(saved))
        progress(Math.min(99, Math.floor(saved.offset * 100 / count)))
      } finally {
        try { session.close() } catch {}
        await erase(base + '.chunk')
      }
    } catch {
      throw new Error('segment_transfer')
    }
  }
  throw new Error()
}
