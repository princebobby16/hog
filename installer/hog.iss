#define Release "..\app\build\windows\x64\runner\Release"
#define Runtime "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Redist\MSVC\14.50.35710\x64\Microsoft.VC145.CRT"

[Setup]
AppId={{7C1E5B0A-3D42-4F6B-9A58-2E8D61F0B7C4}
AppName=hog
AppVersion=1.0.0
DefaultDirName={autopf}\hog
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
CloseApplications=force
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\hog.exe
OutputDir=output
OutputBaseFilename=hog-setup
WizardStyle=modern

[Tasks]
Name: startup; Description: "Start hog with Windows"
Name: desktop; Description: "Add a desktop shortcut"; Flags: unchecked

[Files]
Source: "{#Release}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
Source: "{#Runtime}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Runtime}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Runtime}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\hog"; Filename: "{app}\hog.exe"
Name: "{autodesktop}\hog"; Filename: "{app}\hog.exe"; Tasks: desktop

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "hog"; ValueData: """{app}\hog.exe"" --floating"; Tasks: startup; Flags: uninsdeletevalue

[Run]
Filename: "{app}\hog.exe"; Description: "Open hog"; Flags: nowait postinstall skipifsilent