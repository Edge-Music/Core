import { AudioRendererPlayer, PcmDecoderTool, PcmStreamDecoder, PcmStreamInfo } from '@ospark/free-pcm'
import { PlayerStyle } from '../theme/PlayerStyle'
import { audio } from '@kit.AudioKit'
import { Output, Signals } from './Transport'
import { Dynamics, monitorAudio } from './Dynamics'
import { configure, Sound } from './Sound'

export class PcmOutput implements Output {
  readonly sound = new Sound(profile => {
    if (this.decoder && this.player) { this.sound.limited = !configure(this.decoder, profile) }
  })
  readonly dynamics = new Dynamics()
  private readonly tool = new PcmDecoderTool()
  private readonly style: PlayerStyle
  private focus?: audio.AudioSessionManager
  private muted = false

  constructor(style: PlayerStyle) { this.style = style }

  private async session(): Promise<void> {
    if (!this.style.mixAudio || !canIUse('SystemCapability.Multimedia.Audio.Core')) { return }
    try {
      const manager = audio.getAudioManager().getSessionManager()
      await manager.activateAudioSession({ concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS })
      this.focus = manager
    } catch { this.sound.limited = true }
  }

  private async releaseSession(): Promise<void> {
    const focus = this.focus
    this.focus = undefined
    try { await focus?.deactivateAudioSession() } catch {}
  }

  private async rise(player: AudioRendererPlayer): Promise<void> {
    if (!this.style.fadeAudio && !this.muted) { return }
    try {
      if (this.style.fadeAudio) {
        if (!this.muted) { await player.setVolume(0) }
        player.setVolumeWithRamp(1, 320)
      } else { await player.setVolume(1) }
    } catch {
      try { await player.setVolume(1) } catch { this.sound.limited = true }
    }
    this.muted = false
  }

  private player?: AudioRendererPlayer
  private decoder?: PcmStreamDecoder
  private poll: number = -1
  private abort?: () => void

  cancelPreparation(): void {
    this.abort?.()
  }

  async start(address: string, events: Signals): Promise<void> {
    const decoder: PcmStreamDecoder = this.tool.createStreamDecoder(address, {}, {
      onError: () => { if (this.decoder === decoder) { events.failed() } }
    })
    this.decoder = decoder
    decoder.done.catch(() => {
      if (this.decoder === decoder) { events.failed() }
    })
    let timeout = -1
    const interrupt = new Promise<PcmStreamInfo>((_, reject) => {
      this.abort = () => reject(new Error())
      timeout = setTimeout(() => reject(new Error()), 20000)
    })
    let info: PcmStreamInfo
    try {
      info = await Promise.race([decoder.ready, interrupt])
    } finally {
      clearTimeout(timeout)
      this.abort = undefined
    }
    const player = new AudioRendererPlayer()
    this.sound.limited = !configure(decoder, this.sound.value)
    this.player = player
    await this.session()
    await player.play(monitorAudio(decoder, this.dynamics, info.sampleFormatCode, info.channelCount, info.sampleRate), info)
    await this.rise(player)
    const renderer = player.getRenderer()
    try {
      renderer?.on('outputDeviceChangeWithInfo', (info: audio.AudioStreamDeviceChangeInfo) => {
        if (canIUse('SystemCapability.Multimedia.Audio.Device')) {
          if (this.player === player &&
            info.changeReason === audio.AudioStreamDeviceChangeReason.REASON_OLD_DEVICE_UNAVAILABLE) {
            events.interrupted(false)
          }
        }
      })
      renderer?.on('audioInterrupt', (event: audio.InterruptEvent) => {
        if (this.player !== player) { return }
        if (canIUse('SystemCapability.Multimedia.Audio.Renderer')) {
          switch (event.hintType) {
            case audio.InterruptHint.INTERRUPT_HINT_PAUSE: events.interrupted(true); break
            case audio.InterruptHint.INTERRUPT_HINT_STOP: events.focusLost(); break
            case audio.InterruptHint.INTERRUPT_HINT_RESUME: events.focusReturned(); break
          }
        }
      })
    } catch {
      await this.close()
      throw new Error('audio_interrupt_registration')
    }
    // Decoder completion only means PCM was produced. The renderer may still have audio buffered.
    this.poll = setInterval(() => {
      if (this.player !== player) { return }
      try {
        const position = player.getCurrentPosition()
        const duration = player.getDurationMs()
        events.progress(position, duration)
        if (duration > 0 && position >= Math.max(1, duration - 50)) { events.ended() }
      } catch {
        events.failed()
      }
    }, 250)
  }

  async close(): Promise<void> {
    this.dynamics.reset()
    clearInterval(this.poll)
    this.poll = -1
    const player = this.player
    const decoder = this.decoder
    this.player = undefined
    this.decoder = undefined
    try {
      if (player) { await player.stop() }
    } finally {
      this.muted = false
      await this.releaseSession()
      if (decoder) {
        try { decoder.close() } catch {}
        await Promise.race([decoder.done.catch(() => {}), new Promise<void>(resolve => setTimeout(resolve, 1500))])
      }
    }
  }

  async pause(smooth: boolean = false): Promise<void> {
    const player = this.player
    if (player && canIUse('SystemCapability.Multimedia.Audio.Core') &&
      player.getState() === audio.AudioState.STATE_RUNNING) {
      if (smooth && this.style.fadeAudio) {
        try {
          player.setVolumeWithRamp(0, 160)
          this.muted = true
          await new Promise<void>(resolve => setTimeout(resolve, 165))
        } catch { this.sound.limited = true }
      }
      if (player.getState() === audio.AudioState.STATE_RUNNING) { await player.pause() }
    }
    await this.releaseSession()
  }

  async resume(): Promise<void> {
    if (!this.player) { throw new Error() }
    await this.session()
    await this.player.resume()
    await this.rise(this.player)
  }

  async seek(position: number): Promise<void> {
    if (!this.player) { throw new Error() }
    await this.player.seekTo(position)
    this.dynamics.reset()
  }
}
