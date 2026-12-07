param(
    [string]$Version = "",
    [switch]$SkipBuild,
    [switch]$SkipChecks,
    [switch]$LocalUpload
)

$ErrorActionPreference = "Stop"
$WinDir = Split-Path -Parent $PSScriptRoot
$RepoRoot = Split-Path -Parent $WinDir

Set-Location $WinDir

if ([string]::IsNullOrWhiteSpace($Version)) {
    $tauriConf = Get-Content "apps/desktop/src-tauri/tauri.conf.json" -Raw | ConvertFrom-Json
    $Version = $tauriConf.version
}

$Tag = "windows-v$Version"
Write-Host "Preparing Windows release: $Tag" -ForegroundColor Cyan

if (-not $SkipChecks) {
    Write-Host "[1/4] Running local typecheck & tests..." -ForegroundColor Yellow
    npm run typecheck
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    npm run test:desktop
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    cargo test --workspace
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

if (-not $SkipBuild) {
    Write-Host "[2/4] Building Windows release binary..." -ForegroundColor Yellow
    npm --workspace @tcosmos/desktop exec -- vite build
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    cargo build --release -p tcosmos-desktop
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$ExePath = Join-Path $WinDir "target\release\tcosmos-desktop.exe"
if (-not (Test-Path $ExePath)) {
    throw "Release binary not found at $ExePath"
}

$OutDir = Join-Path $WinDir "release-artifacts"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$ZipPath = Join-Path $OutDir "tCosmos-$Tag-x64.zip"
Write-Host "[3/4] Packaging $ZipPath..." -ForegroundColor Yellow
Compress-Archive -Path $ExePath -DestinationPath $ZipPath -Force

Set-Location $RepoRoot
Write-Host "[4/4] Tagging and pushing $Tag..." -ForegroundColor Yellow

$existingTag = git tag -l $Tag
if (-not $existingTag) {
    git tag -a $Tag -m "tCosmos Windows $Tag"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} else {
    Write-Host "Tag $Tag already exists locally; reusing it." -ForegroundColor DarkYellow
}

if ($LocalUpload) {
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw "GitHub CLI (gh) is required for -LocalUpload. Install gh or omit -LocalUpload to publish via tag push."
    }
    git push origin $Tag --no-verify
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    gh release create $Tag $ZipPath $ExePath --title "tCosmos Windows ($Tag)" --generate-notes
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} else {
    git push origin $Tag
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Pushed tag $Tag — GitHub Actions 'Release Windows' workflow will publish the release." -ForegroundColor Green
}
