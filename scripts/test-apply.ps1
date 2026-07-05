[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $PSCommandPath
$ProjectRoot = Split-Path -Parent $ScriptDir
$ApplyScript = Join-Path $ScriptDir 'apply-soft-token-glow.ps1'
$TempDir = Join-Path $env:TEMP ('soft-token-glow-test-' + [guid]::NewGuid().ToString('N'))
$SettingsPath = Join-Path $TempDir 'settings.json'

New-Item -ItemType Directory -Force -Path $TempDir | Out-Null

function Assert-True {
  param(
    [bool]$Condition,
    [string]$Message
  )

  if (-not $Condition) {
    throw "Assertion failed: $Message"
  }
}

try {
  @'
{
  // Existing user preferences should survive apply and rollback.
  "editor.fontFamily": "'Fira Code', monospace",
  "workbench.colorTheme": "Example Theme",
  "custom-ui-style.external.imports": [
    "file:///C:/keep/other.css",
    "file:///C:/old/soft-token-glow.css",
    "file:///C:/old/codex-token-glow.css"
  ]
}
'@ | Set-Content -LiteralPath $SettingsPath -Encoding UTF8

  $beforeHash = (Get-FileHash -LiteralPath $SettingsPath -Algorithm SHA256).Hash

  & $ApplyScript -CodeUserDir $TempDir -Preset crisp -DryRun | Out-Host
  $afterDryRunHash = (Get-FileHash -LiteralPath $SettingsPath -Algorithm SHA256).Hash
  Assert-True ($beforeHash -eq $afterDryRunHash) 'DryRun should not modify settings.json.'
  Assert-True (-not (Test-Path -LiteralPath (Join-Path $TempDir 'soft-token-glow.css'))) 'DryRun should not write CSS.'

  & $ApplyScript -CodeUserDir $TempDir -Preset crisp | Out-Host

  $applied = Get-Content -LiteralPath $SettingsPath -Raw | ConvertFrom-Json
  $imports = @($applied.'custom-ui-style.external.imports')
  $targetCss = Join-Path $TempDir 'soft-token-glow.css'

  Assert-True ($applied.'editor.fontFamily' -eq "'Fira Code', monospace") 'Apply should leave editor.fontFamily unchanged.'
  Assert-True ($applied.'workbench.colorTheme' -eq 'Example Theme') 'Apply should leave workbench.colorTheme unchanged.'
  Assert-True ($applied.'custom-ui-style.external.loadStrategy' -eq 'refetch') 'Apply should set Custom UI Style loadStrategy to refetch.'
  Assert-True ($imports -contains 'file:///C:/keep/other.css') 'Apply should preserve unrelated Custom UI Style imports.'
  Assert-True (@($imports | Where-Object { $_ -match 'soft-token-glow\.css' }).Count -eq 1) 'Apply should leave exactly one soft-token-glow import.'
  Assert-True (@($imports | Where-Object { $_ -match 'codex-token-glow\.css' }).Count -eq 0) 'Apply should remove legacy codex-token-glow imports.'
  Assert-True (Test-Path -LiteralPath $targetCss) 'Apply should write target CSS.'
  Assert-True (Select-String -LiteralPath $targetCss -Pattern 'preset: crisp' -Quiet) 'Apply should copy the selected preset CSS.'

  & $ApplyScript -CodeUserDir $TempDir -Rollback | Out-Host

  $afterHash = (Get-FileHash -LiteralPath $SettingsPath -Algorithm SHA256).Hash
  Assert-True ($beforeHash -eq $afterHash) 'Rollback should restore settings.json exactly.'

  Write-Host 'All tests passed.'
} finally {
  if (Test-Path -LiteralPath $TempDir) {
    Remove-Item -LiteralPath $TempDir -Recurse -Force
  }
}
