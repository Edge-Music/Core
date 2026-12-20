export interface UserIdentity {
  avatar?: string
  id: string
  name: string
}

export interface Challenge {
  key: string
  url: string
}

export interface PollResult {
  status: number
  credential?: string
}

export interface SignInProvider {
  issue(): Promise<Challenge>
  check(key: string): Promise<PollResult>
  identify(credential: string): Promise<UserIdentity>
}

export interface Session {
  scope?: string
  user: UserIdentity
  credential: string
  endpoint: string
}

export interface SessionStore {
  save(session: Session): Promise<void>
}

interface StorageFailure {
  code?: number
}

export interface SignInView {
  phase: string
  storageCode?: number
  qr?: string
  user?: UserIdentity
}

// One instance per attempt. Schedule the next poll only after the previous request completes.
export class SignIn {
  private active: boolean = true
  private started: boolean = false
  private timer: number = -1
  private readonly provider: SignInProvider
  private readonly store: SessionStore
  private readonly render: (view: SignInView) => void
  private readonly endpoint: string
  private deadline: number = 0

  constructor(provider: SignInProvider, store: SessionStore, endpoint: string, render: (view: SignInView) => void) {
    this.provider = provider
    this.store = store
    this.endpoint = endpoint
    this.render = render
  }

  cancel(): void {
    this.active = false
    if (this.timer !== -1) { clearTimeout(this.timer) }
  }

  private finish(view: SignInView): void {
    if (!this.active) { return }
    this.cancel()
    this.render(view)
  }

  async start(token?: string): Promise<void> {
    if (this.started || !this.active) { return }
    this.started = true
    if (token !== undefined) {
      await this.verify(token.trim())
      return
    }
    this.render({ phase: 'loading' })
    try {
      const challenge = await this.provider.issue()
      if (!this.active) { return }
      if (!challenge.key || !challenge.url) { this.finish({ phase: 'failed' }); return }
      this.deadline = Date.now() + 180000
      this.schedule(challenge, 'waiting')
    } catch {
      this.finish({ phase: 'failed' })
    }
  }

  private schedule(challenge: Challenge, phase: string): void {
    if (!this.active) { return }
    this.render({ phase, qr: challenge.url })
    this.timer = setTimeout(() => { this.poll(challenge) }, 3000)
  }

  private async poll(challenge: Challenge): Promise<void> {
    if (!this.active) { return }
    if (Date.now() >= this.deadline) { this.finish({ phase: 'expired' }); return }
    try {
      const response = await this.provider.check(challenge.key)
      if (!this.active) { return }
      switch (response.status) {
        case -1: this.finish({ phase: 'expired' }); break
        case 0: this.schedule(challenge, 'waiting'); break
        case 1: this.schedule(challenge, 'confirm'); break
        case 2: await this.verify(response.credential ?? ''); break
        default: this.finish({ phase: 'failed' })
      }
    } catch {
      this.schedule(challenge, 'retry')
    }
  }

  private async verify(credential: string): Promise<void> {
    if (!credential || /[\r\n]/.test(credential)) { this.finish({ phase: 'failed' }); return }
    this.render({ phase: 'verifying' })
    try {
      const user = await this.provider.identify(credential)
      if (!this.active) { return }
      if (!user.id || !user.name) { this.finish({ phase: 'failed' }); return }
      this.render({ phase: 'saving' })
      try {
        await this.store.save({ user, credential, endpoint: this.endpoint })
      } catch (error) {
        const code = (error as StorageFailure)?.code
        if (typeof code === 'number' && Number.isInteger(code)) {
          this.finish({ phase: 'storage', storageCode: code })
        } else {
          this.finish({ phase: 'storage' })
        }
        return
      }
      this.finish({ phase: 'connected', user })
    } catch {
      this.finish({ phase: 'failed' })
    }
  }
}
