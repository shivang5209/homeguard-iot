[CmdletBinding()]
param(
    [switch]$InstallNode,
    [switch]$Offline,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $projectRoot
try {
    Write-Host 'HomeGuard portable setup' -ForegroundColor Cyan
    $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
    if (-not $nodeCommand) {
        if ($Offline) { throw 'Node.js is missing. Install the official Node.js LTS runtime before offline setup.' }
        if (-not $InstallNode) {
            throw 'Node.js is missing. Install Node.js LTS from https://nodejs.org, or run setup.cmd -InstallNode to install using Windows Package Manager.'
        }
        $wingetCommand = Get-Command winget -ErrorAction SilentlyContinue
        if (-not $wingetCommand) { throw 'Windows Package Manager is unavailable. Install Node.js LTS from https://nodejs.org, then run setup.cmd again.' }
        & $wingetCommand.Source install --id OpenJS.NodeJS.LTS --exact --source winget
        if ($LASTEXITCODE -ne 0) { throw 'Node.js installation did not complete. Resolve the installer message, then run setup.cmd again.' }
        Write-Host 'Node.js installation completed. Open a new terminal and run setup.cmd again.' -ForegroundColor Green
        exit 0
    }
    $versionText = (& node --version).Trim().TrimStart('v')
    if ($LASTEXITCODE -ne 0) { throw 'Unable to run Node.js.' }
    if ([version]$versionText -lt [version]'20.18.0') { throw "Node.js $versionText is too old. This project requires 20.18.0 or newer. Install the current Node.js LTS runtime, then retry." }
    $npmCommand = Get-Command npm.cmd -ErrorAction SilentlyContinue
    if (-not $npmCommand) { throw 'npm.cmd is missing. Repair your Node.js installation, then retry.' }
    Write-Host "Using Node.js $versionText"
    if (-not (Test-Path -LiteralPath 'package-lock.json')) { throw 'package-lock.json is missing. Copy the complete project or download the source archive again.' }
    $npmArgs = @('ci', '--ignore-scripts', '--no-audit', '--no-fund')
    if ($Offline) { $npmArgs += '--offline' }
    & $npmCommand.Source @npmArgs
    if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed. Check connectivity (or the local npm cache for offline setup) and retry. Existing .env will be preserved.' }
    & node scripts/configure.mjs
    if ($LASTEXITCODE -ne 0) { throw 'Local configuration failed.' }
    if (-not $SkipTests) {
        & $npmCommand.Source test
        if ($LASTEXITCODE -ne 0) { throw 'Project checks failed. Review the test output before starting the demonstration.' }
    }
    Write-Host ''
    Write-Host 'Setup complete. Run start.cmd and keep that window open.' -ForegroundColor Green
    Write-Host 'Open the address printed by the server and use the password shown there.'
    Write-Host 'Edit .env to change the port, password, or network bind address.'
} catch {
    Write-Host "Setup failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
} finally {
    Pop-Location
}
