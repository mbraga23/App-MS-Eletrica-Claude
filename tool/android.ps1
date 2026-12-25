# Gradle's Windows scripts can misinterpret an ampersand in a project path.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = (Select-String -LiteralPath (Join-Path $root 'pubspec.yaml') -Pattern '^version: ([\d.]+)').Matches[0].Groups[1].Value
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('MS-Eletrica-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
foreach ($item in 'android','lib','fonts','assets','pubspec.yaml','pubspec.lock','analysis_options.yaml') {
    Copy-Item -LiteralPath (Join-Path $root $item) -Destination $work -Recurse
}
# Percentuais da empresa e endereço da nuvem: arquivo opcional, fora do repositório.
$extra = @()
$config = Join-Path $root 'config.local.json'
if (Test-Path -LiteralPath $config) {
    Copy-Item -LiteralPath $config -Destination $work
    $extra = @('--dart-define-from-file=config.local.json')
}
Push-Location -LiteralPath $work
try {
    flutter pub get
    if ($LASTEXITCODE -ne 0) {throw 'Falha ao resolver dependências.'}
    flutter build apk --release --no-pub @extra
    if ($LASTEXITCODE -ne 0) {throw 'Falha ao compilar o APK.'}
    $out = Join-Path $root 'output'
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Copy-Item -LiteralPath 'build\app\outputs\flutter-apk\app-release.apk' -Destination (Join-Path $out "MS-Eletrica-$version.apk")
} finally {
    Pop-Location
    Write-Host "Arquivos temporários em $work"
}
