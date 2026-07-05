[CmdletBinding()]
param(
  [ValidateSet('balanced', 'dreamy', 'crisp')]
  [string]$Preset = 'dreamy',

  [string]$CssPath,

  [string]$CodeUserDir,

  [string]$FontFamily,

  [switch]$Rollback,

  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function ConvertTo-PlainHashtable {
  param($Value)

  if ($null -eq $Value) {
    return $null
  }

  if ($Value -is [System.Management.Automation.PSCustomObject]) {
    $hash = [ordered]@{}
    foreach ($property in $Value.PSObject.Properties) {
      $hash[$property.Name] = ConvertTo-PlainHashtable $property.Value
    }
    return $hash
  }

  if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
    return @($Value | ForEach-Object { ConvertTo-PlainHashtable $_ })
  }

  return $Value
}

function Read-Utf8Text {
  param([string]$Path)

  return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8Text {
  param(
    [string]$Path,
    [string]$Text
  )

  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($Path, $Text, $utf8NoBom)
}

function Remove-JsonComments {
  param([string]$Text)

  $builder = New-Object System.Text.StringBuilder
  $inString = $false
  $isEscaped = $false
  $inLineComment = $false
  $inBlockComment = $false

  for ($i = 0; $i -lt $Text.Length; $i++) {
    $char = $Text[$i]
    $next = if ($i + 1 -lt $Text.Length) { $Text[$i + 1] } else { [char]0 }

    if ($inLineComment) {
      if ($char -eq "`r" -or $char -eq "`n") {
        [void]$builder.Append($char)
        $inLineComment = $false
      } else {
        [void]$builder.Append(' ')
      }
      continue
    }

    if ($inBlockComment) {
      if ($char -eq '*' -and $next -eq '/') {
        [void]$builder.Append(' ')
        [void]$builder.Append(' ')
        $i++
        $inBlockComment = $false
      } elseif ($char -eq "`r" -or $char -eq "`n") {
        [void]$builder.Append($char)
      } else {
        [void]$builder.Append(' ')
      }
      continue
    }

    if ($inString) {
      [void]$builder.Append($char)
      if ($isEscaped) {
        $isEscaped = $false
      } elseif ($char -eq '\') {
        $isEscaped = $true
      } elseif ($char -eq '"') {
        $inString = $false
      }
      continue
    }

    if ($char -eq '"') {
      [void]$builder.Append($char)
      $inString = $true
      continue
    }

    if ($char -eq '/' -and $next -eq '/') {
      [void]$builder.Append(' ')
      [void]$builder.Append(' ')
      $i++
      $inLineComment = $true
      continue
    }

    if ($char -eq '/' -and $next -eq '*') {
      [void]$builder.Append(' ')
      [void]$builder.Append(' ')
      $i++
      $inBlockComment = $true
      continue
    }

    [void]$builder.Append($char)
  }

  return $builder.ToString()
}

function Remove-JsonTrailingCommas {
  param([string]$Text)

  $chars = $Text.ToCharArray()
  $inString = $false
  $isEscaped = $false

  for ($i = 0; $i -lt $chars.Length; $i++) {
    $char = $chars[$i]

    if ($inString) {
      if ($isEscaped) {
        $isEscaped = $false
      } elseif ($char -eq '\') {
        $isEscaped = $true
      } elseif ($char -eq '"') {
        $inString = $false
      }
      continue
    }

    if ($char -eq '"') {
      $inString = $true
      continue
    }

    if ($char -eq ',') {
      $nextIndex = $i + 1
      while ($nextIndex -lt $chars.Length -and [char]::IsWhiteSpace($chars[$nextIndex])) {
        $nextIndex++
      }

      if ($nextIndex -lt $chars.Length -and ($chars[$nextIndex] -eq '}' -or $chars[$nextIndex] -eq ']')) {
        $chars[$i] = ' '
      }
    }
  }

  return -join $chars
}

function ConvertFrom-JsoncText {
  param(
    [string]$Text,
    [string]$Path
  )

  try {
    $json = Remove-JsonTrailingCommas (Remove-JsonComments $Text)
    return $json | ConvertFrom-Json
  } catch {
    throw "Could not parse JSON/JSONC file: $Path. $($_.Exception.Message)"
  }
}

function Read-Settings {
  param([string]$Path)

  if (-not (Test-Path -LiteralPath $Path)) {
    return [ordered]@{}
  }

  $raw = Read-Utf8Text -Path $Path
  if ([string]::IsNullOrWhiteSpace($raw)) {
    return [ordered]@{}
  }

  $parsed = ConvertFrom-JsoncText -Text $raw -Path $Path
  $settings = ConvertTo-PlainHashtable $parsed
  if ($settings -is [System.Collections.IDictionary]) {
    return $settings
  }

  return [ordered]@{}
}

function Save-Settings {
  param(
    [System.Collections.IDictionary]$Settings,
    [string]$Path
  )

  $json = $Settings | ConvertTo-Json -Depth 30
  Write-Utf8Text -Path $Path -Text ($json + [Environment]::NewLine)
}

function Get-FileUri {
  param([string]$Path)

  $resolved = Resolve-Path -LiteralPath $Path
  return ([System.Uri]$resolved.ProviderPath).AbsoluteUri
}

function Set-UniqueGlowImport {
  param(
    [System.Collections.IDictionary]$Settings,
    [string]$CssUri
  )

  $key = 'custom-ui-style.external.imports'
  $existing = @()

  if ($Settings.Contains($key) -and $null -ne $Settings[$key]) {
    if ($Settings[$key] -is [string]) {
      $existing = @($Settings[$key])
    } elseif ($Settings[$key] -is [System.Collections.IEnumerable]) {
      $existing = @($Settings[$key] | ForEach-Object { [string]$_ })
    }
  }

  $preserved = @($existing | Where-Object {
      $_ -and ($_ -notmatch '(?i)(soft-token-glow|codex-token-glow).*\.css($|[?#])')
    })

  $Settings[$key] = @($preserved + $CssUri)
}

function Get-SelectedCssPath {
  param(
    [string]$ExplicitCssPath,
    [string]$SelectedPreset,
    [string]$ProjectRoot
  )

  if (-not [string]::IsNullOrWhiteSpace($ExplicitCssPath)) {
    return (Resolve-Path -LiteralPath $ExplicitCssPath).ProviderPath
  }

  $presetPath = Join-Path $ProjectRoot "presets\$SelectedPreset.css"
  return (Resolve-Path -LiteralPath $presetPath).ProviderPath
}

function Restore-PreviousApply {
  param(
    [string]$ManifestPath,
    [string]$SettingsPath,
    [string]$TargetCssPath
  )

  if (-not (Test-Path -LiteralPath $ManifestPath)) {
    throw "No rollback manifest found: $ManifestPath"
  }

  $manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json

  if ($manifest.hadSettings) {
    Copy-Item -LiteralPath $manifest.settingsBackupPath -Destination $SettingsPath -Force
  } elseif (Test-Path -LiteralPath $SettingsPath) {
    Remove-Item -LiteralPath $SettingsPath -Force
  }

  if ($manifest.hadCss) {
    Copy-Item -LiteralPath $manifest.cssBackupPath -Destination $TargetCssPath -Force
  } elseif (Test-Path -LiteralPath $TargetCssPath) {
    Remove-Item -LiteralPath $TargetCssPath -Force
  }

  Write-Host "Restored settings state: $SettingsPath"
  Write-Host "Restored CSS state: $TargetCssPath"
  Write-Host 'Run Developer: Reload Window in VS Code.'
}

if ([string]::IsNullOrWhiteSpace($CodeUserDir)) {
  if ([string]::IsNullOrWhiteSpace($env:APPDATA)) {
    throw 'APPDATA is empty. Pass -CodeUserDir to choose a VS Code user settings folder.'
  }

  $CodeUserDir = Join-Path $env:APPDATA 'Code\User'
}

$ScriptDir = Split-Path -Parent $PSCommandPath
$ProjectRoot = Split-Path -Parent $ScriptDir
$SettingsPath = Join-Path $CodeUserDir 'settings.json'
$TargetCssPath = Join-Path $CodeUserDir 'soft-token-glow.css'
$BackupDir = Join-Path $CodeUserDir 'soft-token-glow-backups'
$ManifestPath = Join-Path $BackupDir 'latest-verified-apply.json'

if ($Rollback) {
  Restore-PreviousApply -ManifestPath $ManifestPath -SettingsPath $SettingsPath -TargetCssPath $TargetCssPath
  return
}

$SelectedCssPath = Get-SelectedCssPath -ExplicitCssPath $CssPath -SelectedPreset $Preset -ProjectRoot $ProjectRoot

if ($DryRun) {
  $settings = Read-Settings -Path $SettingsPath
  $currentImports = @()
  if ($settings.Contains('custom-ui-style.external.imports')) {
    $currentImports = @($settings['custom-ui-style.external.imports'])
  }

  Write-Host 'Dry run only. No files were changed.'
  Write-Host "Preset: $Preset"
  Write-Host "Source CSS: $SelectedCssPath"
  Write-Host "Target CSS: $TargetCssPath"
  Write-Host "Settings: $SettingsPath"
  Write-Host "Existing import count: $($currentImports.Count)"
  if (-not [string]::IsNullOrWhiteSpace($FontFamily)) {
    Write-Host "Would set editor.fontFamily: $FontFamily"
  } else {
    Write-Host 'Would leave editor.fontFamily unchanged.'
  }
  return
}

New-Item -ItemType Directory -Force -Path $CodeUserDir, $BackupDir | Out-Null

$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$hadSettings = Test-Path -LiteralPath $SettingsPath
$hadCss = Test-Path -LiteralPath $TargetCssPath
$settingsBackupPath = Join-Path $BackupDir "settings.$timestamp.json"
$cssBackupPath = Join-Path $BackupDir "soft-token-glow.$timestamp.css"

if ($hadSettings) {
  Copy-Item -LiteralPath $SettingsPath -Destination $settingsBackupPath -Force
}

if ($hadCss) {
  Copy-Item -LiteralPath $TargetCssPath -Destination $cssBackupPath -Force
}

$manifest = [ordered]@{
  appliedAt = (Get-Date).ToString('o')
  preset = $Preset
  sourceCssPath = $SelectedCssPath
  settingsPath = $SettingsPath
  cssPath = $TargetCssPath
  hadSettings = $hadSettings
  settingsBackupPath = if ($hadSettings) { $settingsBackupPath } else { $null }
  hadCss = $hadCss
  cssBackupPath = if ($hadCss) { $cssBackupPath } else { $null }
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ManifestPath -Encoding UTF8

Copy-Item -LiteralPath $SelectedCssPath -Destination $TargetCssPath -Force

$settings = Read-Settings -Path $SettingsPath
$cssUri = Get-FileUri -Path $TargetCssPath
$settings['custom-ui-style.external.loadStrategy'] = 'refetch'
Set-UniqueGlowImport -Settings $settings -CssUri $cssUri

if (-not [string]::IsNullOrWhiteSpace($FontFamily)) {
  $settings['editor.fontFamily'] = $FontFamily
}

Save-Settings -Settings $settings -Path $SettingsPath

$verified = Read-Settings -Path $SettingsPath
$imports = @()
if ($verified.Contains('custom-ui-style.external.imports')) {
  $imports = @($verified['custom-ui-style.external.imports'])
}

$glowImports = @($imports | Where-Object { $_ -match '(?i)soft-token-glow.*\.css($|[?#])' })
if ($glowImports.Count -ne 1) {
  throw "Verification failed: expected one soft-token-glow CSS import, found $($glowImports.Count)."
}

Write-Host "Applied preset: $Preset"
Write-Host "CSS written to: $TargetCssPath"
Write-Host "VS Code settings updated: $SettingsPath"
Write-Host "Backup manifest written to: $ManifestPath"
Write-Host "Rollback command: powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Rollback"
Write-Host 'Run Developer: Reload Window in VS Code.'
