import { cover } from '../music/Catalog'
import { http } from '@kit.NetworkKit'
import { image } from '@kit.ImageKit'
import { fileIo as fs } from '@kit.CoreFileKit'

export async function thumbnail(url: string): Promise<ArrayBuffer> {
  if (url.startsWith('file://')) {
    try {
      const file = await fs.open(url, fs.OpenMode.READ_ONLY)
      try {
        const size = (await fs.stat(file.fd)).size
        if (size < 1 || size > 4194304) { throw new Error() }
        const data = new ArrayBuffer(size)
        if (await fs.read(file.fd, data) !== size) { throw new Error() }
        return data
      } finally { await fs.close(file) }
    } catch { throw new Error('thumbnail_local') }
  }
  const request = http.createHttp()
  try {
    try {
      const response = await request.request(cover(url, 320), {
        expectDataType: http.HttpDataType.ARRAY_BUFFER, maxLimit: 4194304, connectTimeout: 5000, readTimeout: 7000
      })
      if (response.responseCode !== 200 || !(response.result instanceof ArrayBuffer)) { throw new Error() }
      const source = image.createImageSource(response.result)
      try {
        const info = await source.getImageInfo()
        if (info.size.width * info.size.height > 24000000) { throw new Error() }
        const map = await source.createPixelMap({ desiredSize: { width: 240, height: 240 } })
        try {
          const packer = image.createImagePacker()
          try { return await packer.packToData(map, { format: 'image/jpeg', quality: 82 }) }
          finally { await packer.release() }
        } finally { await map.release() }
      } finally { await source.release() }
    } catch {
      throw new Error('thumbnail_decode')
    }
  } finally { request.destroy() }
}

export async function withThumbnail(folder: string, bytes: ArrayBuffer, publish: (fd: number, index: number) => Promise<void>, count: number = 1): Promise<void> {
  const path = folder + '/widget-thumbnail.jpg'
  try {
    const handle = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE)
    try {
      if (await fs.write(handle.fd, bytes) !== bytes.byteLength) { throw new Error() }
      for (let index = 0; index < count; index++) {
        const input = await fs.open(path, fs.OpenMode.READ_ONLY)
        try { await publish(input.fd, index) } finally { await fs.close(input) }
      }
    } finally {
      await fs.close(handle)
      try { await fs.unlink(path) } catch {}
    }
  } catch {
    throw new Error('thumbnail_publish')
  }
}
