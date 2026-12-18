# Instala os drivers que acompanham o Sistema de Pesagem e configura as
# impressoras USB ligadas ao PC. Roda no final da instalação e pelo atalho
# "Configurar impressoras" do Menu Iniciar (pede administrador).
#
#  1. Drivers da pasta "drivers": impressoras de etiqueta e de cupom
#     (Elgin L42 Pro, Epson TM-T20X, Zebra, Xprinter...) e o adaptador
#     USB-serial CH340 da balança.
#  2. Cada porta USB de impressora com aparelho ligado e sem impressora
#     criada ganha uma impressora: com o driver do fabricante quando ele
#     é conhecido; senão com o "Generic / Text Only" do Windows, que serve
#     para qualquer impressora ESC/POS ou TSPL — o sistema manda os
#     comandos prontos (RAW), sem depender do driver.
param(
  [string]$DriversDir = (Join-Path $PSScriptRoot 'drivers'),
  [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
$log = Join-Path $env:ProgramData 'SistemaDePesagem\setup_printers.log'
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
function Write-Log($msg) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $msg"
  Write-Host $line
  if (-not $DryRun) { Add-Content -Path $log -Value $line -Encoding UTF8 }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).
  IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $DryRun) {
  Start-Process powershell -Verb RunAs -ArgumentList @(
    '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-DriversDir', "`"$DriversDir`""
  )
  return
}

# --- 1. Drivers ------------------------------------------------------------
if (Test-Path $DriversDir) {
  foreach ($inf in Get-ChildItem $DriversDir -Recurse -Filter *.inf) {
    Write-Log "Instalando driver $($inf.Name)"
    if (-not $DryRun) { pnputil /add-driver "$($inf.FullName)" /install | Out-Null }
  }
}

# Nome do driver de impressora -> padrão do nome que o aparelho informa
# pela USB. A ordem importa: o primeiro que casar é usado.
$knownDrivers = [ordered]@{
  'ELGIN L42Pro'                = 'ELGIN|L42|4BARCODE4B'
  'EPSON TM-T(203dpi) Receipt6' = 'TM-T20|TM-T(8|88)'
  'ZDesigner ZD220-203dpi ZPL'  = 'ZD220|ZD230'
  'Xprinter XP-370B'            = 'XP-?3[67]0|3B-370'
}
$generic = 'Generic / Text Only'

$available = @{}
foreach ($name in @($knownDrivers.Keys) + $generic) {
  if (Get-PrinterDriver -Name $name -ErrorAction SilentlyContinue) { $available[$name] = $true; continue }
  if ($DryRun) { continue }
  try {
    Add-PrinterDriver -Name $name -ErrorAction Stop
    $available[$name] = $true
    Write-Log "Driver de impressora disponível: $name"
  } catch {
    if ($name -eq $generic) { Write-Log "AVISO: não foi possível adicionar '$generic': $_" }
  }
}

# --- 2. Impressoras nas portas USB -----------------------------------------
$usedPorts = @(Get-Printer -ErrorAction SilentlyContinue | ForEach-Object PortName)
$present = @{}
Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | ForEach-Object { $present[$_.InstanceId.ToUpper()] = $true }

$classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\{28d78fad-5a12-11d1-ae5b-0000f803a8c2}'
foreach ($iface in Get-ChildItem $classKey -ErrorAction SilentlyContinue) {
  $params = Get-ItemProperty "$($iface.PSPath)\#\Device Parameters" -ErrorAction SilentlyContinue
  if ($null -eq $params -or $null -eq $params.'Port Number') { continue }
  $instance = (Get-ItemProperty $iface.PSPath -ErrorAction SilentlyContinue).DeviceInstance
  if (-not $instance -or -not $present[$instance.ToUpper()]) { continue }

  $port = '{0}{1:D3}' -f $params.'Base Name', $params.'Port Number'
  if ($usedPorts -contains $port) { continue }

  $description = "$($params.'Port Description')".Trim()
  $driver = $generic
  foreach ($entry in $knownDrivers.GetEnumerator()) {
    if ($available[$entry.Key] -and $description -match $entry.Value) { $driver = $entry.Key; break }
  }
  if (-not $available[$driver] -and -not $DryRun) { Write-Log "Sem driver para $port ($description)"; continue }

  $name = if ($description -and $description -ne 'UnknownPrinter') { $description } else { "Impressora $port" }
  if (Get-Printer -Name $name -ErrorAction SilentlyContinue) { $name = "$name ($port)" }

  Write-Log "Criando impressora '$name' na porta $port com o driver '$driver'"
  if (-not $DryRun) {
    try { Add-Printer -Name $name -DriverName $driver -PortName $port -ErrorAction Stop }
    catch { Write-Log "AVISO: falha ao criar '$name': $_" }
  }
}

Write-Log 'Configuração de impressoras concluída.'
