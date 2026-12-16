[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$appRoot = Join-Path $projectRoot 'flutter_app'
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Error 'Flutter is not on PATH yet. Finish the SDK installation, reopen PowerShell and run this command again.'
    exit 1
}
# Keep a recovery copy of the hand-written modules before platform generation.
# This command does not install packages, run tests, or build the application.
$backup = Join-Path $projectRoot ('.data/flutter-scaffold-backup-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $backup -Force | Out-Null
foreach ($entry in @('lib', 'pubspec.yaml', 'analysis_options.yaml')) {
    Copy-Item -LiteralPath (Join-Path $appRoot $entry) -Destination (Join-Path $backup $entry) -Recurse
}
Push-Location -LiteralPath $appRoot
try {
    & flutter create --platforms=android,web --org=com.shivang --project-name=homeguard --empty --no-pub .
    if ($LASTEXITCODE -ne 0) { throw 'Platform generation failed. Your source backup is preserved in .data.' }
} finally {
    # Restore these exact source files in case the SDK's generator changed them.
    foreach ($entry in @('lib', 'pubspec.yaml', 'analysis_options.yaml')) {
        if ($entry -eq 'lib') {
            Get-ChildItem -LiteralPath (Join-Path $backup 'lib') | ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $appRoot 'lib') -Recurse -Force
            }
        } else {
            Copy-Item -LiteralPath (Join-Path $backup $entry) -Destination (Join-Path $appRoot $entry) -Force
        }
    }
    Pop-Location
}
Write-Host 'Android and web scaffolds prepared. Hand-written dashboard modules retained.' -ForegroundColor Green
Write-Host 'When ready: cd flutter_app; flutter pub get; flutter run -d edge'
Write-Host 'No analysis, tests, package installation, or build was run by this script.'
