; Inno Setup 6 script — Dumbbell Desktop (Flutter, native, no PHP/MariaDB/Nginx inside)
; Program files go to Program Files; customer data lives in C:\ProgramData\DumbbellDesktop
; and is NEVER touched by install, upgrade or uninstall.

#define MyAppName "Dumbbell Desktop"
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#define MyAppExe "dumbbell_desktop.exe"

[Setup]
AppId={{B3C1D2E4-7F10-4A55-9D3B-DUMBBELLDESK1}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
DefaultDirName={autopf}\DumbbellDesktop
DefaultGroupName={#MyAppName}
PrivilegesRequired=admin
OutputDir=..\dist
OutputBaseFilename=Dumbbell-Setup-v{#MyAppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExe}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: checkedonce
Name: "autostart"; Description: "Start Dumbbell with Windows"; Flags: unchecked

[Dirs]
; Customer data folder: created once, left untouched on upgrade/uninstall.
Name: "{commonappdata}\DumbbellDesktop"; Permissions: users-modify; Flags: uninsneveruninstall

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"; Tasks: desktopicon

[Registry]
Root: HKLM; Subkey: "SOFTWARE\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "DumbbellDesktop"; ValueData: """{app}\{#MyAppExe}"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{app}\{#MyAppExe}"; Description: "Launch Dumbbell Desktop"; Flags: nowait postinstall skipifsilent
