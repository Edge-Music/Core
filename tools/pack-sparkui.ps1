param(
  [string]$SparkOutput = "$PSScriptRoot/../../SparkUI/library/build/default/outputs/default",
  [string]$NcmOutput = "$PSScriptRoot/../.hvigor/ncm-sdk/ncmapi/build/default/outputs/default"
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$stage = "$root/.hvigor/spark-$([guid]::NewGuid())"
New-Item -ItemType Directory $stage | Out-Null
tar -xzf "$root/libs/sparkui.har" -C $stage
if ($LASTEXITCODE) { throw 'Could not extract SparkUI' }
function Add-VerifiedSourceMap([string]$OutputDir, [string]$HarName, [string]$Original, [string]$Package) {
  if ((Get-FileHash "$OutputDir/$HarName.har").Hash -ne (Get-FileHash $Original).Hash) {
    throw "Release HAR mismatch for $HarName"
  }
  Copy-Item "$OutputDir/mapping/sourceMaps.map" "$Package/ets/sourceMaps.map" -Force
}
Add-VerifiedSourceMap $SparkOutput 'library' "$root/libs/sparkui.har" "$stage/package"
# Restore the return type omitted by the HAR declaration emitter for @Styles.
Get-ChildItem "$stage/package/src/main/ets" -Recurse -Filter '*.d.ets' | ForEach-Object {
  $code = Get-Content $_.FullName -Raw
  $fixed = $code -creplace '(?m)^(    (?:normalStyle|pressedStyle|clearNormal|clearPressed|removeNormal|removePressed)\(\));', '$1: void;'
  if ($fixed -cne $code) { [IO.File]::WriteAllText($_.FullName, $fixed) }
}
# Hvigor also merges files named string.json as permission reasons. SparkUI has no permissions.
Get-ChildItem "$stage/package/src/main/resources/*/element/string.json" | ForEach-Object {
  Rename-Item -LiteralPath $_.FullName -NewName 'spark_strings.json'
}
tar -czf "$stage/library.har" -C $stage package
if ($LASTEXITCODE) { throw 'SparkUI packaging failed' }
Copy-Item "$stage/library.har" "$root/libs/sparkui-compat.har" -Force


New-Item -ItemType Directory "$stage/ncm" | Out-Null
tar -xzf "$root/libs/ncmapi.har" -C "$stage/ncm"
if ($LASTEXITCODE) { throw 'Could not extract ncmapi' }
Add-VerifiedSourceMap $NcmOutput 'ncmapi' "$root/libs/ncmapi.har" "$stage/ncm/package"
tar -czf "$stage/ncmapi.har" -C "$stage/ncm" package
if ($LASTEXITCODE) { throw 'ncmapi packaging failed' }
Copy-Item "$stage/ncmapi.har" "$root/libs/ncmapi-compat.har" -Force
