; Instalador Windows do Sistema de Pesagem (Inno Setup 6).
; Gere com: powershell -ExecutionPolicy Bypass -File installer\build_installer.ps1

#define AppName "Sistema de Pesagem"
#define AppExe "pesagem_totem.exe"
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#ifndef RedistDir
  #define RedistDir "redist"
#endif

[Setup]
AppId={{6E2B7C1A-8F4D-4B7E-9C2A-5D3F1E0A9B47}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Exatta PDV
DefaultDirName={autopf}\Sistema de Pesagem
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=Output
OutputBaseFilename=SistemaDePesagem-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "Criar atalho na Área de Trabalho"; GroupDescription: "Atalhos:"
Name: "autostart"; Description: "Iniciar o sistema junto com o Windows"; GroupDescription: "Inicialização:"
Name: "printers"; Description: "Instalar drivers (Elgin L42 Pro, Epson TM-T20X, Zebra, Xprinter, balança CH340) e configurar as impressoras USB ligadas"; GroupDescription: "Impressoras:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Runtime do Visual C++ ao lado do executável: o app abre mesmo em PCs
; sem o "Visual C++ Redistributable" instalado.
Source: "{#RedistDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
; Drivers de impressoras e do adaptador da balança + script que os instala
; e cria as impressoras nas portas USB.
Source: "drivers\*"; DestDir: "{app}\drivers"; Flags: ignoreversion recursesubdirs createallsubdirs skipifsourcedoesntexist
Source: "setup_printers.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Desinstalar {#AppName}"; Filename: "{uninstallexe}"
Name: "{group}\Configurar impressoras"; Filename: "powershell.exe"; Parameters: "-ExecutionPolicy Bypass -File ""{app}\setup_printers.ps1"""; IconFilename: "{sys}\shell32.dll"; IconIndex: 16
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Registry]
; Abre com o Windows para todos os usuários do PC.
Root: HKLM; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "SistemaDePesagem"; ValueData: """{app}\{#AppExe}"""; Flags: uninsdeletevalue; Tasks: autostart
; Remove a entrada antiga que apontava para a pasta de desenvolvimento
; (evita abrir duas cópias do sistema ao ligar o PC).
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "PesagemTotem"; Flags: deletevalue

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\setup_printers.ps1"""; StatusMsg: "Instalando drivers e configurando impressoras..."; Flags: runhidden waituntilterminated; Tasks: printers
Filename: "{app}\{#AppExe}"; Description: "Abrir o {#AppName} agora"; Flags: nowait postinstall skipifsilent

; O banco de dados (Documentos\pesagem_totem.sqlite) não é apagado ao
; desinstalar: produtos, configurações e histórico continuam lá.
