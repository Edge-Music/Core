param(
  [string]$Previous = (Join-Path $PSScriptRoot '../../MusicEnjoy'),
  [string]$Studio = 'C:/Program Files/Huawei/DevEco Studio',
  [string]$ReleaseProfile
)
$ErrorActionPreference = 'Stop'
if ($ReleaseProfile) { $ReleaseProfile = (Resolve-Path -LiteralPath $ReleaseProfile).Path }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$stage = Join-Path $root ('.hvigor/rc-' + [Guid]::NewGuid().ToString('N'))
$profile = Join-Path $stage 'build-profile.json5'
$legacy = (Resolve-Path (Join-Path $Previous 'build-profile.json5')).Path
$parser = Join-Path $Studio 'tools/hvigor/hvigor-ohos-plugin/node_modules/json5'
New-Item -ItemType Directory -Path "$stage/entry" -Force | Out-Null
foreach ($part in 'AppScope','hvigor','libs','hvigorfile.ts','local.properties','oh-package.json5','oh-package-lock.json5',
    'entry/src','entry/build-profile.json5','entry/hvigorfile.ts','entry/obfuscation-rules.txt','entry/oh-package.json5','entry/oh-package-lock.json5') {
  Copy-Item -LiteralPath (Join-Path $root $part) -Destination (Join-Path $stage $part) -Recurse
}
Push-Location $stage
try {
  $prepare = @"
const fs = require('fs')
const [parser, oldFile, current, profileOverride] = process.argv.slice(1)
const json5 = require(parser)
const read = path => json5.parse(fs.readFileSync(path,'utf8'))
const release = read(oldFile).app.signingConfigs.find(item => item.name === 'r')
const project = read(current)
const app = read('AppScope/app.json5').app
if (!release || app.bundleName !== 'zone.yby.seamusic') throw Error('Unexpected app or signing configuration')
if (profileOverride) release.material.profile = profileOverride
for (const key of ['storeFile','profile','certpath']) fs.accessSync(release.material[key])
const p7b = fs.readFileSync(release.material.profile,'utf8')
if (!p7b.includes(app.bundleName) || !p7b.includes('release')) throw Error('Release profile mismatch')
project.app.signingConfigs = [release]
project.app.products[0].signingConfig = 'r'
fs.writeFileSync('build-profile.json5', JSON.stringify(project,null,2),{flag:'wx'})
"@
  node -e $prepare $parser $legacy "$root/build-profile.json5" $ReleaseProfile
  if ($LASTEXITCODE -ne 0) { throw 'Release profile check failed' }
  & "$Studio/tools/ohpm/bin/ohpm.bat" install *> install.log
  if ($LASTEXITCODE -ne 0) { throw "Dependency installation failed in $stage" }
  devecocli check arkts *> check.log
  if ($LASTEXITCODE -ne 0) { throw "ArkTS check failed in $stage" }
  devecocli build --product default --build-mode release --signing-config r *> release.log
  if ($LASTEXITCODE -ne 0) { throw "Release build failed in $stage" }
  $output = @(Get-ChildItem -LiteralPath "$stage/build" -Recurse -File -Filter '*-signed.app')
  if ($output.Count -ne 1) { throw "Expected a single signed APP in $stage" }
  $dest = Join-Path $root 'build/release'
  New-Item -ItemType Directory -Path $dest -Force | Out-Null
  $signed = Join-Path $dest 'MusicTogether-3.5.0-signed.app'
  Copy-Item -LiteralPath $output[0].FullName -Destination $signed
  Get-FileHash $signed
} finally {
  Pop-Location
  if (Test-Path -LiteralPath $profile) { Remove-Item -LiteralPath $profile }
}
