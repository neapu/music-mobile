[CmdletBinding()]
param(
    [string]$VersionName = "",
    [int]$VersionCode = 0,
    [string]$OutputDir = "",
    [string]$KeystorePath = "C:\Users\neapu\android\neapu-android-release-key.jks",
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $ProjectRoot "dist"
}

function Resolve-JavaHome {
    if ($env:JAVA_HOME -and (Test-Path (Join-Path $env:JAVA_HOME "bin\java.exe"))) {
        return $env:JAVA_HOME
    }

    $candidates = @(
        "C:\Program Files\Android\Android Studio\jbr",
        (Join-Path $env:LOCALAPPDATA "Programs\Android Studio\jbr"),
        "C:\Program Files\JetBrains\Android Studio\jbr"
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path (Join-Path $candidate "bin\java.exe"))) {
            return $candidate
        }
    }

    $javaCmd = Get-Command java -ErrorAction SilentlyContinue
    if ($javaCmd) {
        return (Split-Path (Split-Path $javaCmd.Source -Parent) -Parent)
    }

    throw "No JDK/JBR found. Please set JAVA_HOME or install Android Studio."
}

function Get-PubspecVersion([string]$PubspecFile) {
    $lines = Get-Content -Path $PubspecFile -Encoding UTF8
    foreach ($line in $lines) {
        if ($line -match '^\s*version:\s*([^+\s]+)(?:\+(\d+))?\s*$') {
            return @{
                Name = $Matches[1]
                Code = if ($Matches[2]) { [int]$Matches[2] } else { 1 }
            }
        }
    }
    return @{ Name = "1.0.0"; Code = 1 }
}

function Read-PlainSecret([string]$Prompt) {
    $sec = Read-Host -Prompt $Prompt -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Read-PropertiesFile([string]$Path) {
    $map = @{}
    if (-not (Test-Path $Path)) { return $map }
    foreach ($rawLine in (Get-Content -Path $Path -Encoding UTF8)) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrEmpty($line) -or $line.StartsWith("#") -or $line.StartsWith("!")) { continue }
        $idx = $line.IndexOf("=")
        if ($idx -gt 0) {
            $k = $line.Substring(0, $idx).Trim()
            $v = $line.Substring($idx + 1).Trim()
            $map[$k] = $v
        }
    }
    return $map
}

function Detect-KeystoreAlias([string]$KeytoolExe, [string]$StoreFile, [string]$StorePassword) {
    if (-not (Test-Path $KeytoolExe)) { return "" }
    $output = & $KeytoolExe -list -keystore $StoreFile -storepass $StorePassword 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to unlock keystore '$StoreFile'. Please check the keystore password."
    }
    $aliases = @()
    foreach ($line in $output) {
        if ($line -match '^([^,\s]+),\s*.*PrivateKeyEntry') {
            $aliases += $Matches[1]
        }
    }
    if ($aliases.Count -eq 1) {
        return $aliases[0]
    }
    return ""
}

$javaHome = Resolve-JavaHome
$env:JAVA_HOME = $javaHome
$keytoolExe = Join-Path $javaHome "bin\keytool.exe"
Write-Host "[Neapu Music Flutter] JAVA_HOME = $javaHome" -ForegroundColor Cyan

$pubspecPath = Join-Path $ProjectRoot "pubspec.yaml"
$pubVer = Get-PubspecVersion -PubspecFile $pubspecPath
$effectiveVersion = if (-not [string]::IsNullOrWhiteSpace($VersionName)) {
    $VersionName.Trim()
} else {
    $pubVer.Name
}
$effectiveCode = if ($VersionCode -gt 0) { $VersionCode } else { $pubVer.Code }

$keystorePropsPath = Join-Path $ProjectRoot "keystore.properties"
$props = Read-PropertiesFile -Path $keystorePropsPath

$resolvedStoreFile = if (-not [string]::IsNullOrWhiteSpace($props["storeFile"])) {
    $props["storeFile"]
} elseif (-not [string]::IsNullOrWhiteSpace($env:NEAPU_KEYSTORE_PATH)) {
    $env:NEAPU_KEYSTORE_PATH
} else {
    $KeystorePath
}

if (-not (Test-Path $resolvedStoreFile)) {
    throw "Release keystore not found: $resolvedStoreFile"
}

$resolvedStorePass = if (-not [string]::IsNullOrWhiteSpace($props["storePassword"])) {
    $props["storePassword"]
} else {
    $env:NEAPU_KEYSTORE_PASSWORD
}
$resolvedAlias = if (-not [string]::IsNullOrWhiteSpace($props["keyAlias"])) {
    $props["keyAlias"]
} else {
    $env:NEAPU_KEY_ALIAS
}
$resolvedKeyPass = if (-not [string]::IsNullOrWhiteSpace($props["keyPassword"])) {
    $props["keyPassword"]
} else {
    $env:NEAPU_KEY_PASSWORD
}

$promptedForSecrets = $false
if ([string]::IsNullOrWhiteSpace($resolvedStorePass)) {
    Write-Host "[Neapu Music Flutter] Release Keystore: $resolvedStoreFile" -ForegroundColor Cyan
    $resolvedStorePass = Read-PlainSecret -Prompt "Enter keystore password"
    if ([string]::IsNullOrWhiteSpace($resolvedStorePass)) {
        throw "Keystore password is required for release signing."
    }
    $promptedForSecrets = $true
}

if ([string]::IsNullOrWhiteSpace($resolvedAlias)) {
    $detectedAlias = Detect-KeystoreAlias -KeytoolExe $keytoolExe -StoreFile $resolvedStoreFile -StorePassword $resolvedStorePass
    if (-not [string]::IsNullOrWhiteSpace($detectedAlias)) {
        Write-Host "[Neapu Music Flutter] Auto-detected keyAlias: $detectedAlias" -ForegroundColor Green
        $resolvedAlias = $detectedAlias
    } else {
        $resolvedAlias = (Read-Host -Prompt "Enter key alias").Trim()
        if ([string]::IsNullOrWhiteSpace($resolvedAlias)) {
            throw "Key alias is required for release signing."
        }
    }
    $promptedForSecrets = $true
}

if ([string]::IsNullOrWhiteSpace($resolvedKeyPass)) {
    $inputKeyPass = Read-PlainSecret -Prompt "Enter key password (press Enter to reuse keystore password)"
    $resolvedKeyPass = if ([string]::IsNullOrWhiteSpace($inputKeyPass)) { $resolvedStorePass } else { $inputKeyPass }
    $promptedForSecrets = $true
}

if ($promptedForSecrets -and (-not (Test-Path $keystorePropsPath))) {
    $saveAnswer = (Read-Host -Prompt "Save to gitignored keystore.properties for future one-click builds? [Y/n]").Trim()
    if ([string]::IsNullOrEmpty($saveAnswer) -or $saveAnswer -match '^[Yy]') {
        $normalizedPath = $resolvedStoreFile -replace '\\', '/'
        $propsContent = @(
            "storeFile=$normalizedPath",
            "storePassword=$resolvedStorePass",
            "keyAlias=$resolvedAlias",
            "keyPassword=$resolvedKeyPass"
        ) -join "`n"
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($keystorePropsPath, "$propsContent`n", $utf8NoBom)
        Write-Host "[Neapu Music Flutter] Saved signing config to $keystorePropsPath (gitignored)" -ForegroundColor Green
    }
}

$env:NEAPU_KEYSTORE_PATH = $resolvedStoreFile
$env:NEAPU_KEYSTORE_PASSWORD = $resolvedStorePass
$env:NEAPU_KEY_ALIAS = $resolvedAlias
$env:NEAPU_KEY_PASSWORD = $resolvedKeyPass

Write-Host "[Neapu Music Flutter] Signing with: $resolvedStoreFile (alias: $resolvedAlias)" -ForegroundColor Green

Push-Location $ProjectRoot
try {
    if (-not $SkipTests) {
        Write-Host "[Neapu Music Flutter] Running flutter test..." -ForegroundColor Cyan
        & flutter test
        if ($LASTEXITCODE -ne 0) {
            throw "flutter test failed with exit code $LASTEXITCODE"
        }
    }

    $buildArgs = @("build", "apk", "--release", "--build-name=$effectiveVersion", "--build-number=$effectiveCode")
    Write-Host "[Neapu Music Flutter] Running: flutter $($buildArgs -join ' ')" -ForegroundColor Cyan
    & flutter @buildArgs
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build apk failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

$sourceApk = Join-Path $ProjectRoot "build\app\outputs\flutter-apk\app-release.apk"
if (-not (Test-Path $sourceApk)) {
    throw "Release APK not found at $sourceApk"
}

if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$safeVersion = ($effectiveVersion -replace '[^0-9A-Za-z._-]', '-')
$targetApkName = "neapu-music-v$safeVersion-release.apk"
$targetApkPath = Join-Path $OutputDir $targetApkName
$targetShaPath = "$targetApkPath.sha256"

Copy-Item -Path $sourceApk -Destination $targetApkPath -Force

$sha256 = (Get-FileHash -Path $targetApkPath -Algorithm SHA256).Hash.ToLowerInvariant()
$shaContent = "$sha256  $targetApkName`n"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($targetShaPath, $shaContent, $utf8NoBom)

$apkSizeMb = [Math]::Round((Get-Item $targetApkPath).Length / 1MB, 2)

Write-Host ""
Write-Host "================ Release Build Complete ================" -ForegroundColor Green
Write-Host "APK    : $targetApkPath ($apkSizeMb MB)"
Write-Host "SHA256 : $targetShaPath"
Write-Host "Hash   : $sha256"
Write-Host "========================================================" -ForegroundColor Green
