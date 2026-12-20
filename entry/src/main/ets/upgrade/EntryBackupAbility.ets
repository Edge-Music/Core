import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit'

// Framework-managed restore uses the file allowlist. Never start playback or sign in here.
export default class EntryBackupAbility extends BackupExtensionAbility {
  async onBackup(): Promise<void> {}
  async onRestore(_version: BundleVersion): Promise<void> {}
}
