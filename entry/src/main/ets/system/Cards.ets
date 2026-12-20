import { Entry } from '../music/Catalog'
import { Shelf } from '../music/Shelf'
import { util } from '@kit.ArkTS'
import { thumbnail, withThumbnail } from './CardCover'
import { formBindingData, formProvider } from '@kit.FormKit'
import { Playback, Transport } from '../playback/Transport'

export class Cards {
  static artwork?: (song: Entry) => string
  private static track?: Entry
  private static token = ''
  private static shelf?: Shelf
  private static folder = ''
  private static liked = false
  private static failed = false
  private static bytes?: ArrayBuffer
  private static requested = ''
  private static song = ''
  private static subtitle = ''
  private static line = ''
  private static playing = false
  private static updating = false
  private static pending = false
  private static retryAt = 0

  static attach(shelf: Shelf, folder: string): void {
    Cards.shelf = shelf
    Cards.folder = folder
  }

  static detach(): void {
    Cards.artwork = undefined
    Cards.shelf = undefined
    Cards.folder = ''
    Cards.bytes = undefined
    Cards.token = ''
  }

  static refresh(): void {
    Cards.pending = true
    Cards.flush()
  }

  private static async load(token: string, url: string): Promise<void> {
    Cards.requested = token
    try {
      const bytes = await thumbnail(url)
      if (token !== Cards.token) { return }
      Cards.bytes = bytes
      Cards.refresh()
    } catch {
      if (token === Cards.token) {
        Cards.requested = ''
        Cards.retryAt = Date.now() + 15000
      }
    }
  }

  static data(formId: string, kind: string, fd: number = -1): formBindingData.FormBindingData {
    const art = fd >= 0 ? Cards.token + '.jpg' : ''
    const formImages: Record<string, number> = {}
    if (art) { formImages[art] = fd }
    return formBindingData.createFormBindingData({ formId, kind, song: Cards.song,
      art, formImages, token: Cards.token, liked: Cards.liked, heartFailed: Cards.failed,
      canLike: !!Cards.track && Cards.track.provider !== 'local' && !!Cards.token,
      subtitle: Cards.subtitle, playing: Cards.playing,
      line: Cards.line })
  }

  static update(value: Playback, line: string, force: boolean = false): void {
    const song = value.track?.title ?? ''
    const subtitle = value.track?.subtitle ?? ''
    const playing = value.phase === 'playing'
    const track = value.track
    const prior = Cards.track
    const switched = prior?.id !== track?.id || prior?.owner !== track?.owner || prior?.provider !== track?.provider ||
      prior?.cover !== track?.cover
    if (switched) {
      Cards.track = track
      Cards.token = track && Cards.shelf ? util.generateRandomUUID() : ''
      Cards.bytes = undefined
      Cards.failed = false
      Cards.retryAt = 0
    }
    const liked = !switched && !force ? Cards.liked : track ? Cards.shelf?.contains('hearts', track) ?? false : false
    const changed = switched || Cards.liked !== liked || force || song !== Cards.song || subtitle !== Cards.subtitle || playing !== Cards.playing
    if (!changed && Cards.line === line) { return }
    Cards.liked = liked
    Cards.song = song
    Cards.subtitle = subtitle
    Cards.playing = playing
    Cards.line = line
    Cards.pending = true
    Cards.flush()
  }

  private static async flush(): Promise<void> {
    if (Cards.updating) { return }
    Cards.updating = true
    try {
      while (Cards.pending) {
        Cards.pending = false
        try {
          const forms = await formProvider.getPublishedRunningFormInfos()
          const mine = forms.filter(form => form.abilityName === 'EntryFormAbility')
          if (!mine.length) { continue }
          const token = Cards.token
          const cover = Cards.track ? (Cards.artwork?.(Cards.track) || Cards.track.cover)
            .replace(/^http:\/\/([a-z0-9.-]+\.music\.126\.net)\//i, 'https://$1/') : ''
          if (token && cover && (cover.startsWith('https://') || cover.startsWith('file://')) && Cards.requested !== token && Date.now() >= Cards.retryAt) {
            Cards.load(token, cover)
          }
          // Each recipient gets its own file descriptor. A stale or removed form must
          // never prevent the next instance from receiving transport state and lyrics.
          const publish = async (fd: number, index: number = 0): Promise<void> => {
            const form = mine[index]
            if (!form || token !== Cards.token) { return }
            try {
              await formProvider.updateForm(form.formId, Cards.data(form.formId, form.formName, fd))
            } catch {
              if (fd >= 0 && token === Cards.token) {
                try { await formProvider.updateForm(form.formId, Cards.data(form.formId, form.formName)) } catch {}
              }
            }
          }
          if (Cards.bytes) {
            try {
              await withThumbnail(Cards.folder, Cards.bytes, publish, mine.length)
              continue
            } catch { /* Keep text and controls live if the cover cannot be staged. */ }
          }
          for (let index = 0; index < mine.length; index++) { await publish(-1, index) }
        } catch {}
      }
    } finally { Cards.updating = false }
  }

  static async command(raw: string, transport: Transport, ready: Promise<void>): Promise<void> {
    try {
      const args = JSON.parse(raw) as Record<string, string>
      if (!args.formId || !['0', '1', '2', '3', '4', '5'].includes(args.playActionType)) { return }
      await ready
      const form = await formProvider.getPublishedRunningFormInfoById(args.formId)
      if (form.abilityName !== 'EntryFormAbility') { return }
      switch (args.playActionType) {
        case '0': transport.pause(); break
        case '1': transport.play(); break
        case '2': transport.step(-1); break
        case '3': transport.step(1); break
        case '4':
        case '5':
          if (!args.token || args.token !== Cards.token || !Cards.shelf || !Cards.track) { return }
          const saved = await Cards.shelf.cardFavorite(Cards.track, args.playActionType === '4',
            () => args.token === Cards.token)
          if (args.token === Cards.token) {
            Cards.failed = !saved
            Cards.liked = Cards.shelf?.contains('hearts', Cards.track) ?? false
            Cards.refresh()
          }
      }
    } catch {}
  }
}
