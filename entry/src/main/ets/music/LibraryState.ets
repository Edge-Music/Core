import { SButton, SEmpty, SEmptyHeader, SEmptyDescription, SEmptyMedia, SSkeleton, SparkAnim, SparkUI } from '@ospark/sparkui'

@ComponentV2
export struct LibraryState {
  @Require @Param message: Resource
  @Param icon: string = 'folder'
  @Param action: Resource | undefined = undefined
  @Param loading: boolean = false
  @Event activate: () => void = () => {}

  build() {
    Column() {
      if (this.loading) {
        SSkeleton({ preset: 'list', motion: 'shimmer' }).accessibilityText(this.message)
      } else {
        SEmpty({ compact: true }) {
          SEmptyHeader() {
            SEmptyMedia({ icon: this.icon, variant: 'icon' })
            SEmptyDescription({ text: this.message })
          }
          if (this.action) {
            SButton({ text: this.action, variant: 'secondary', sizing: 'sm' }).onClick(() => this.activate())
          }
        }
      }
    }.width('100%')
    .transition(SparkAnim.enter(SparkUI.theme, 'tabs', 'fast', 0.99, 4))
  }
}
