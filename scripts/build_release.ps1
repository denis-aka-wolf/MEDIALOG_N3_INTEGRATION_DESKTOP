[CmdletBinding()]
param(
    [string]$Version,
    [string]$Date = (Get-Date -Format "yyyy-MM-dd"),
    [switch]$SkipAnalyze
)

$ErrorActionPreference = "Stop"

function Stop-Build {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    Write-Host ""
    Write-Host "[ОШИБКА] $Message" -ForegroundColor Red
    exit 1
}

$ProjectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $ProjectRoot

$PubspecPath = Join-Path $ProjectRoot "pubspec.yaml"
if (-not (Test-Path -LiteralPath $PubspecPath)) {
    Stop-Build "Файл pubspec.yaml не найден. Запустите сценарий из каталога проекта Flutter."
}

$Pubspec = Get-Content -LiteralPath $PubspecPath -Raw
$PubspecVersionMatch = [regex]::Match(
    $Pubspec,
    '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?\s*$'
)
if (-not $PubspecVersionMatch.Success) {
    Stop-Build "Версия в pubspec.yaml должна иметь формат MAJOR.MINOR.PATCH или MAJOR.MINOR.PATCH+BUILD."
}

$CurrentMajor = [int]$PubspecVersionMatch.Groups[1].Value
$CurrentMinor = [int]$PubspecVersionMatch.Groups[2].Value
$CurrentPatch = [int]$PubspecVersionMatch.Groups[3].Value
$CurrentBuild = $null
if ($PubspecVersionMatch.Groups[4].Success) {
    $CurrentBuild = [int]$PubspecVersionMatch.Groups[4].Value
}

if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = "$CurrentMajor.$CurrentMinor.$CurrentPatch"
}
else {
    $Version = $Version.Trim()
    if ($Version -notmatch '^\d+\.\d+\.\d+$') {
        Stop-Build "Параметр -Version должен иметь формат MAJOR.MINOR.PATCH, например 0.1.13."
    }
}

$OutputRoot = Join-Path $ProjectRoot "out"
$ReleaseName = "medialog_n3_integration_v$Version"
$ReleasePath = Join-Path $OutputRoot $ReleaseName
$BuildPath = Join-Path $ProjectRoot "build\windows\x64\runner\Release"
$ExecutableName = "medialog_n3_integration_desktop.exe"
$ExecutablePath = Join-Path $ReleasePath $ExecutableName

Write-Host ""
Write-Host "MEDIALOG N3 DESKTOP - СБОРКА ДЛЯ WINDOWS" -ForegroundColor Cyan
Write-Host "Версия релиза : $Version"
Write-Host "Каталог       : $ReleasePath"
Write-Host ""

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Stop-Build "Flutter не найден в PATH. Установите Flutter и перезапустите PowerShell."
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Stop-Build "Git не найден в PATH. Он необходим для фиксации следующей версии."
}

$GitRoot = git rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($GitRoot)) {
    Stop-Build "Каталог проекта не является Git-репозиторием."
}
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    Stop-Build "В Git уже есть staged-изменения. Сначала закоммитьте их или уберите из индекса, чтобы сценарий не включил их в коммит версии."
}
git diff --quiet -- pubspec.yaml
if ($LASTEXITCODE -ne 0) {
    Stop-Build "pubspec.yaml содержит незакоммиченные изменения. Сначала сохраните их отдельным коммитом."
}
$Branch = git branch --show-current
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($Branch)) {
    Stop-Build "Не удалось определить текущую Git-ветку."
}
git remote get-url origin 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Не настроен Git remote origin. Невозможно отправить новую версию в репозиторий."
}

$WindowsPath = Join-Path $ProjectRoot "windows"
if (-not (Test-Path -LiteralPath $WindowsPath)) {
    Write-Host "Среда запуска Windows не найдена. Создаём файлы платформы Windows..." -ForegroundColor Yellow
    flutter create --platforms=windows .
    if ($LASTEXITCODE -ne 0) {
        Stop-Build "Не удалось создать файлы платформы Windows."
    }
}

Write-Host "[1/4] Загрузка зависимостей..." -ForegroundColor Cyan
flutter pub get
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Не удалось загрузить зависимости Flutter."
}

if (-not $SkipAnalyze) {
    Write-Host "[2/4] Статический анализ кода..." -ForegroundColor Cyan
    flutter analyze
    if ($LASTEXITCODE -ne 0) {
        Stop-Build "Статический анализ завершился с ошибками. Исправьте их или повторите запуск с параметром -SkipAnalyze."
    }
}
else {
    Write-Host "[2/4] Статический анализ пропущен." -ForegroundColor Yellow
}

Write-Host "[3/4] Сборка приложения для Windows..." -ForegroundColor Cyan
flutter build windows --release
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Не удалось собрать приложение для Windows."
}

$SqlBridgeProject = Join-Path $ProjectRoot "tools\\sql_server_bridge\\Medialog.SqlBridge.csproj"
if (-not (Test-Path -LiteralPath $SqlBridgeProject -PathType Leaf)) {
    Stop-Build "Не найден проект SQL bridge: $SqlBridgeProject"
}
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Stop-Build "Для сборки SQL bridge требуется .NET 10 SDK (команда dotnet не найдена)."
}
Write-Host "[3a/4] Сборка SQL Server bridge..." -ForegroundColor Cyan
dotnet publish $SqlBridgeProject --configuration Release --runtime win-x64 --self-contained true -p:PublishSingleFile=true -o $BuildPath
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Не удалось собрать SQL Server bridge."
}

if (-not (Test-Path -LiteralPath $BuildPath -PathType Container)) {
    Stop-Build "Каталог с результатами сборки не найден: $BuildPath"
}

$BuiltExecutable = Join-Path $BuildPath $ExecutableName
if (-not (Test-Path -LiteralPath $BuiltExecutable -PathType Leaf)) {
    Stop-Build "После сборки не найден исполняемый файл: $BuiltExecutable"
}

Write-Host "[4/4] Копирование файлов приложения..." -ForegroundColor Cyan
New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null

if (Test-Path -LiteralPath $ReleasePath) {
    # Сохраняем локальную базу данных при повторной сборке в тот же каталог версии.
    Get-ChildItem -LiteralPath $ReleasePath -Force |
        Where-Object { $_.Name -ne "data" } |
        Remove-Item -Recurse -Force
}
else {
    New-Item -ItemType Directory -Path $ReleasePath -Force | Out-Null
}

Copy-Item -Path (Join-Path $BuildPath "*") -Destination $ReleasePath -Recurse -Force

if (-not (Test-Path -LiteralPath $ExecutablePath -PathType Leaf)) {
    Stop-Build "Исполняемый файл не был скопирован в каталог релиза: $ExecutablePath"
}

$BuildInfoLines = @(
    "MEDIALOG N3 INTEGRATION DESKTOP"
    "Version: $Version"
    "Target platform: Windows x64"
    "Configuration: Release"
    ""
    "Локальное хранилище SQLite включено. Каталог данных по умолчанию: data рядом с EXE."
    "Промышленная интеграция с Медиалог SQL, N3.Health, ФРМО/ФРМР и CryptoPro ещё находится в разработке."
)
$BuildInfo = $BuildInfoLines -join [Environment]::NewLine

$BuildInfoPath = Join-Path $ReleasePath "BUILD_INFO.txt"
Set-Content -LiteralPath $BuildInfoPath -Value $BuildInfo -Encoding UTF8

# Следующую patch-версию записываем только после полной сборки и копирования артефакта.
$NextPatch = $CurrentPatch + 1
$NextVersion = "$CurrentMajor.$CurrentMinor.$NextPatch"
if ($null -ne $CurrentBuild) {
    $NextBuild = $CurrentBuild + 1
    $NextVersionInPubspec = "$NextVersion+$NextBuild"
}
else {
    $NextVersionInPubspec = $NextVersion
}

$UpdatedPubspec = [regex]::Replace(
    $Pubspec,
    '(?m)^version:\s*\d+\.\d+\.\d+(?:\+\d+)?\s*$',
    "version: $NextVersionInPubspec",
    1
)
if ($UpdatedPubspec -eq $Pubspec) {
    Stop-Build "Не удалось обновить version в pubspec.yaml. Релиз собран, но версия не зафиксирована."
}
Set-Content -LiteralPath $PubspecPath -Value $UpdatedPubspec -Encoding UTF8

git add -- pubspec.yaml
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Не удалось добавить pubspec.yaml в Git. Релиз собран; версия обновлена локально."
}

git commit -m "chore(release): bump version to $NextVersionInPubspec"
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Не удалось создать коммит новой версии. Релиз собран; проверьте Git и pubspec.yaml."
}

git push origin $Branch
if ($LASTEXITCODE -ne 0) {
    Stop-Build "Коммит $NextVersionInPubspec создан локально, но отправить его в origin/$Branch не удалось."
}

Write-Host ""
Write-Host "Сборка успешно завершена." -ForegroundColor Green
Write-Host "Каталог релиза : $ReleasePath" -ForegroundColor Green
Write-Host "Исполняемый файл: $ExecutablePath" -ForegroundColor Green
Write-Host "Следующая версия: $NextVersionInPubspec" -ForegroundColor Green
Write-Host "Коммит отправлен в origin/$Branch." -ForegroundColor Green
