; Windows installer. Built by release.ps1, which passes AppVersion, Redist and
; OutputDir. Installs for the current user, so it needs no administrator.
[Setup]
AppId={{8E0B7C54-3E0B-4C1C-9B7B-5CF1D0A7E2B6}
AppName=scaniT
AppVersion={#AppVersion}
AppPublisher=Shahriar Sakib
AppPublisherURL=https://github.com/shahriar62b/scaniT
DefaultDirName={localappdata}\Programs\scaniT
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
LicenseFile=..\LICENSE
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\scaniT.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
CloseApplications=force
RestartApplications=no
OutputDir={#OutputDir}
OutputBaseFilename=scaniT-{#AppVersion}-windows-setup

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; Leaves no outdated files behind after an update. Scans are stored elsewhere.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.dll"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
Source: "{#Redist}\msvcp140*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Redist}\vcruntime140*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\scaniT"; Filename: "{app}\scaniT.exe"
Name: "{autodesktop}\scaniT"; Filename: "{app}\scaniT.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\scaniT.exe"; Description: "{cm:LaunchProgram,scaniT}"; Flags: nowait postinstall skipifsilent
; After an update from inside the app, which runs silently.
Filename: "{app}\scaniT.exe"; Flags: nowait skipifnotsilent
