import { image } from '@kit.ImageKit'
import { http } from '@kit.NetworkKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { cover } from '../music/Catalog'

async function decode(source: image.ImageSource): Promise<image.PixelMap> {
  try {
    const size = (await source.getImageInfo()).size
    if (size.width * size.height > 24000000) { throw new Error('artwork_size') }
    return await source.createPixelMap({ desiredSize: { width: 480, height: 480 } })
  } finally { await source.release() }
}

export async function sessionArtwork(url: string): Promise<image.PixelMap | undefined> {
  if (url.startsWith('file://')) {
    try {
      const file = await fs.open(url, fs.OpenMode.READ_ONLY)
      try { return await decode(image.createImageSource(file.fd)) } finally { await fs.close(file) }
    } catch { return undefined }
  }
  const address = cover(url, 480).replace(/^http:\/\/([a-z0-9.-]+\.music\.126\.net)\//i, 'https://$1/')
  if (!address.startsWith('https://')) { return undefined }
  const request = http.createHttp()
  try {
    const response = await request.request(address, { expectDataType: http.HttpDataType.ARRAY_BUFFER,
      maxLimit: 4194304, connectTimeout: 5000, readTimeout: 7000 })
    if (response.responseCode !== 200 || !(response.result instanceof ArrayBuffer)) { return undefined }
    return await decode(image.createImageSource(response.result))
  } catch { return undefined } finally { request.destroy() }
}
