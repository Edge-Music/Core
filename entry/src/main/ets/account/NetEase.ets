import { Cookie, loginQrCheck, loginQrKey, NcmClient, userAccount } from 'ncmapi'
import { Challenge, PollResult, SignInProvider, UserIdentity } from './SignIn'

interface ProfileResponse {
  profile?: NetEaseProfile
}

interface NetEaseProfile {
  userId: number
  nickname: string
  avatarUrl?: string
}

export class NetEase implements SignInProvider {
  private readonly client = new NcmClient()

  private ready: boolean = false

  private async prepare(): Promise<void> {
    if (this.ready) { return }
    const init = await this.client.initialize()
    if (!init.xeapiKeyReady) { throw new Error() }
    this.ready = true
  }

  async issue(): Promise<Challenge> {
    await this.prepare()
    const key = (await loginQrKey(this.client, {})).body['unikey']
    if (typeof key !== 'string' || !key) { throw new Error() }
    return { key, url: 'https://music.163.com/login?codekey=' + encodeURIComponent(key) }
  }

  async check(key: string): Promise<PollResult> {
    const response = await loginQrCheck(this.client, { key })
    const status = Number(response.body['code']) - 801
    if (status !== 2) { return { status } }
    const received = Cookie.parse(response.cookieString())
    const session = new Cookie()
    for (const name of ['MUSIC_U', '__csrf', 'NMTID']) {
      const value = received.get(name)
      if (value) { session.set(name, value) }
    }
    return { status, credential: session.has('MUSIC_U') ? session.toRawString() : '' }
  }

  async identify(credential: string): Promise<UserIdentity> {
    await this.prepare()
    const result = await userAccount(this.client, { cookie: credential })
    const user = result.cast<ProfileResponse>().body.profile
    if (!user || !Number.isSafeInteger(user.userId) || user.userId <= 0 || typeof user.nickname !== 'string') {
      throw new Error()
    }
    const resultUser: UserIdentity = { id: String(user.userId), name: user.nickname }
    if (typeof user.avatarUrl === 'string' && user.avatarUrl.length <= 512 &&
      /^https:\/\/[a-z0-9.-]+\/[^\s?#]*$/i.test(user.avatarUrl)) { resultUser.avatar = user.avatarUrl }
    return resultUser
  }
}
