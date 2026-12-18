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

& $iscc "/DAppVersion=$version" (Join-Path $PSScriptRoot 'pesagem_totem.iss')
if ($LASTEXITCODE -ne 0) { throw 'Falha ao gerar o instalador.' }

Write-Host "Instalador: $(Join-Path $PSScriptRoot "Output\SistemaDePesagem-Setup-$version.exe")"
