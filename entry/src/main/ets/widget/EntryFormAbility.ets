import { Want } from '@kit.AbilityKit'
import { FormExtensionAbility, formBindingData, formInfo } from '@kit.FormKit'
import { Cards } from '../system/Cards'

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const id = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] ?? '')
    const kind = String(want.parameters?.[formInfo.FormParam.NAME_KEY] ?? '')
    setTimeout(() => Cards.refresh(), 300)
    return Cards.data(id, kind)
  }

  onUpdateForm(id: string): void {
    Cards.refresh()
  }
}
