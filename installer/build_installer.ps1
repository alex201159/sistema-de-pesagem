# Compila o app em Release e gera o instalador Windows (Inno Setup 6).
# Uso: powershell -ExecutionPolicy Bypass -File installer\build_installer.ps1 [-SkipBuild]
param([switch]$SkipBuild)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root

$iscc = @(
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 nao encontrado. Instale em https://jrsoftware.org/isdl.php' }

$version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value)

if (-not $SkipBuild) {
  flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw 'Falha ao compilar o app.' }
}

# DLLs de runtime do Visual C++ (64 bits) — copiadas por este PowerShell
# 64 bits, porque o ISCC (32 bits) leria as de 32 bits do SysWOW64.
$redist = Join-Path $PSScriptRoot 'redist'
New-Item -ItemType Directory -Force $redist | Out-Null
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item "$env:WINDIR\System32\$dll" $redist -Force
}

# Drivers que vão junto no instalador, copiados do repositório de drivers
# deste Windows (pacotes já assinados). Para incluir outro modelo, instale
# o driver neste PC e acrescente o nome do .inf original na lista.
$driverInfs = @(
  'elgin',      # Elgin L42 Pro (etiqueta)
  'ea6instmt',  # Epson TM-T20X e família TM-T (cupom 80 mm)
  'zdesigner',  # Zebra ZDesigner (etiqueta)
  'xprinter',   # Xprinter XP-370B e similares (etiqueta)
  'ch341ser',   # adaptador USB-serial CH340/CH341 da balança
  'ch343ser'    # adaptador USB-serial CH343
)
$drivers = Join-Path $PSScriptRoot 'drivers'
if (Test-Path $drivers) { Remove-Item $drivers -Recurse -Force }
New-Item -ItemType Directory -Force $drivers | Out-Null
$repo = "$env:WINDIR\System32\DriverStore\FileRepository"
foreach ($inf in $driverInfs) {
  $src = Get-ChildItem $repo -Directory -Filter "$inf.inf_amd64_*" |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $src) { Write-Warning "Driver '$inf' não está instalado neste PC — fica fora do instalador."; continue }
  Copy-Item $src.FullName (Join-Path $drivers $inf) -Recurse -Force
  Write-Host "Driver incluído: $inf"
}

& $iscc "/DAppVersion=$version" (Join-Path $PSScriptRoot 'pesagem_totem.iss')
if ($LASTEXITCODE -ne 0) { throw 'Falha ao gerar o instalador.' }

Write-Host "Instalador: $(Join-Path $PSScriptRoot "Output\SistemaDePesagem-Setup-$version.exe")"
