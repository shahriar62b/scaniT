# Builds and tests a release, and uploads it to GitHub as a draft.
#
#   1. Raise `version:` in pubspec.yaml (both parts, e.g. 1.1.0+2).
#   2. Add a "## 1.1.0" section to CHANGELOG.md. The app shows it to users.
#   3. Commit, push, and run:  powershell -ExecutionPolicy Bypass -File tool\release.ps1
#   4. Try the files from the draft, then publish it on GitHub. Installed apps
#      offer the update within a day.
#   5. Then put the new version in the links in docs\index.html, commit and push.
#      The page finds new versions by itself; the links are its fallback.
#
# -BuildOnly makes the files in build\release without uploading anything.
param([switch]$BuildOnly, [string]$Flutter = 'D:\dev\flutter\bin\flutter.bat')
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
function Invoke-Step([string]$name, [scriptblock]$step) {
    Write-Host "== $name"
    & $step | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$name failed" }
}

$pubspec = Get-Content pubspec.yaml -Raw
if ($pubspec -notmatch '(?m)^version: (\d+\.\d+\.\d+)\+\d+') { throw 'No version in pubspec.yaml' }
$version = $Matches[1]
$changelog = Get-Content CHANGELOG.md -Raw -Encoding UTF8
if ($changelog -notmatch "(?ms)^## $([regex]::Escape($version))\s*\r?\n(.*?)(?=^## |\z)") { throw "CHANGELOG.md has no section for $version" }
$notes = $Matches[1].Trim()
if (-not (Test-Path android\key.properties)) { throw 'android\key.properties is missing, so the APK could not update installed apps' }
if (-not $BuildOnly) {
    if (git status --porcelain) { throw 'Commit your changes first' }
    git fetch -q origin
    if ((git rev-parse HEAD) -ne (git rev-parse origin/main)) { throw 'Push main first' }
    if (git ls-remote --tags origin "v$version") { throw "Version $version is already published" }
}

$out = Join-Path (Get-Location) 'build\release'
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory $out | Out-Null

Invoke-Step 'Tests' { & $Flutter test -r failures-only }
# One file for every phone, and a smaller one for each kind of processor. The
# updater in the app picks by these names, so do not change them.
$apks = [ordered]@{
    'android'       = 'android-arm,android-arm64'
    'android-arm64' = 'android-arm64'
    'android-arm32' = 'android-arm'
}
foreach ($name in $apks.Keys) {
    Invoke-Step $name { & $Flutter build apk --release --target-platform $apks[$name] }
    Copy-Item build\app\outputs\flutter-apk\app-release.apk "$out\scaniT-$version-$name.apk"
}
Invoke-Step 'Windows' { & $Flutter build windows --release }
$redist = Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
    Sort-Object FullName | Select-Object -Last 1
if (-not $redist) { throw 'The Visual C++ runtime files were not found' }
$iscc = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 is missing: winget install JRSoftware.InnoSetup' }
Invoke-Step 'Installer' { & $iscc /Qp "/DAppVersion=$version" "/DRedist=$($redist.FullName)" "/DOutputDir=$out" tool\installer.iss }

Get-ChildItem $out | ForEach-Object { '{0}  {1:N1} MB' -f $_.Name, ($_.Length / 1MB) }
if ($BuildOnly) { return }

$notesFile = Join-Path $out 'notes.md'
[IO.File]::WriteAllText($notesFile, $notes)
Invoke-Step 'Draft release' {
    gh release create "v$version" (Get-ChildItem $out -Include *.apk, *.exe -Recurse).FullName `
        --draft --target main --title "scaniT $version" --notes-file $notesFile
}
