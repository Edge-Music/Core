import { util } from '@kit.ArkTS'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { Provider } from './Catalog'

function fingerprint(values: string[]): Uint8Array {
  if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
    try {
      const md = cryptoFramework.createMd('SHA256')
      md.updateSync({ data: new util.TextEncoder().encodeInto(JSON.stringify(values)) })
      return md.digestSync().data
    } catch {
      throw new Error('account_digest')
    }
  }
  throw new Error('digest_unavailable')
}

export function bindKey(provider: Provider, endpoint: string, uid: string): string {
  return new util.Base64Helper().encodeToStringSync(fingerprint([provider, endpoint, uid]))
}

export function migratedId(id: string): string {
  const bytes = fingerprint(['MusicEnjoy', '3.2', 'aggregation_playlist', id])
  let result = ''
  for (let i = 0; i < 16; i++) {
    if (i === 4 || i === 6 || i === 8 || i === 10) { result += '-' }
    result += bytes[i].toString(16).padStart(2, '0')
  }
  return result
}
