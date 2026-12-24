#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{8E4C7A21-9F3B-4D15-A6E2-1B5C8F40D912}}
AppName=IA Local (Qwen4-35B-A3B)
AppVersion={#AppVersion}
AppPublisher=diegoeguz90
AppPublisherURL=https://github.com/diegoeguz90/ia-local
DefaultDirName={localappdata}\Programs\IA-Local
DefaultGroupName=IA Local
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
CloseApplications=yes
RestartApplications=yes
SetupIconFile=..\assets\AppIcon.ico
UninstallDisplayIcon={app}\IALocal.exe
OutputDir=..\dist
OutputBaseFilename=IA-Local-Setup-{#AppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear acceso directo en el Escritorio"; GroupDescription: "Accesos directos:"

[Files]
Source: "..\publish\IALocal.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\qwen4.bat"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\IA Local"; Filename: "{app}\IALocal.exe"
Name: "{group}\Desinstalar IA Local"; Filename: "{uninstallexe}"
Name: "{autodesktop}\IA Local"; Filename: "{app}\IALocal.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\IALocal.exe"; Description: "Abrir IA Local (Asistente de instalación y Panel de Control)"; Flags: nowait postinstall skipifsilent
