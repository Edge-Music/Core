import { rcp } from '@kit.RemoteCommunicationKit'
import { url } from '@kit.ArkTS'
import { Challenge, PollResult, SignInProvider, UserIdentity } from './SignIn'

interface Envelope {
  code: number
  data: Record<string, Object>
}

export function endpointValid(value: string): boolean {
  if (!/^https:\/\//i.test(value) || /[\s#\\]/.test(value)) { return false }
  try {
    const target = new url.URL(value)
    return !!target.hostname && !target.username && !target.password
  } catch {
    return false
  }
}

export class Omsp implements SignInProvider {
  private readonly base: string
  private readonly query: string

  constructor(endpoint: string) {
    if (!endpointValid(endpoint)) { throw new Error() }
    const split = endpoint.indexOf('?')
    this.base = (split < 0 ? endpoint : endpoint.slice(0, split)).replace(/\/+$/, '')
    this.query = split < 0 ? '' : endpoint.slice(split + 1)
  }

  private async request(path: string, key?: string, token?: string, fields?: Record<string, string>): Promise<Record<string, Object>> {
    const params: string[] = []
    if (this.query) { params.push(this.query) }
    if (key) { params.push('key=' + encodeURIComponent(key)) }
    if (fields) {
      for (const field of Object.keys(fields)) {
        params.push(encodeURIComponent(field) + '=' + encodeURIComponent(fields[field]))
      }
    }
    const address = this.base + path + (params.length ? '?' + params.join('&') : '')
    const headers: rcp.RequestHeaders = { 'Client': 'EdgeMusic-30005000' }
    if (token) { headers['Token'] = token }
    try {
      const session = rcp.createSession({ requestConfiguration: {
        transfer: { autoRedirect: false, timeout: { connectMs: 8000, transferMs: 15000 } }
      } })
      try {
        const response = await session.fetch(new rcp.Request(address, path === '/song/like' ? 'PUT' : 'GET', headers))
        if (response.statusCode !== 200) { throw new Error() }
        const result = response.toJSON() as Envelope
        if (result?.code !== 0 || !result.data) { throw new Error() }
        return result.data
      } finally {
        session.close()
      }
    } catch {
      throw new Error('omsp_request')
    }
  }

  async get<T>(path: string, token: string, fields: Record<string, string>): Promise<T> {
    if (path === '/song/like') { throw new Error() }
    return await this.request(path, undefined, token, fields) as T
  }

  async favorite(token: string, id: string, wanted: boolean): Promise<void> {
    const result = await this.request('/song/like', undefined, token,
      { 'id': id, 'like': String(wanted) } as Record<string, string>)
    if (String(result['id']) !== id || result['like'] !== wanted) { throw new Error() }
  }

  async issue(): Promise<Challenge> {
    const key = (await this.request('/connect/qr/key'))['unikey']
    if (typeof key !== 'string' || !key) { throw new Error() }
    const data = await this.request('/connect/qr/create', key)
    const link = data['qrurl']
    if (typeof link === 'string' && link.trim() && !/^data:/i.test(link)) { return { key, url: link } }
    const picture = data['qrimg']
    if (typeof picture !== 'string' || picture.length > 524288 ||
      !/^data:image\/(png|jpeg|jpg|webp);base64,[A-Za-z0-9+/]+={0,2}$/.test(picture)) { throw new Error() }
    return { key, url: picture }
  }

  async check(key: string): Promise<PollResult> {
    const data = await this.request('/connect/qr/check', key)
    const cookie = data['cookie']
    return { status: Number(data['status']), credential: typeof cookie === 'string' ? cookie : '' }
  }

  async identify(credential: string): Promise<UserIdentity> {
    const data = await this.request('/connect/status', undefined, credential)
    const name = data['name']
    const id = data['id']
    if (typeof name !== 'string' || (typeof id !== 'string' && typeof id !== 'number')) { throw new Error() }
    const user: UserIdentity = { id: String(id), name }
    const avatar = data['avatar']
    if (typeof avatar === 'string' && avatar.length <= 512 && !avatar.includes('?') && endpointValid(avatar)) {
      user.avatar = avatar
    }
    return user
  }
}
