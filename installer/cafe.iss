; Builds CafeSetup.exe from the Windows release build.
;   1. flutter build windows --release
;   2. ISCC.exe installer\cafe.iss

#define AppName "RasaBhojan"
#define AppVersion "1.0.0"
#define AppExe "cafe.exe"
#define ReleaseDir "..\build\windows\x64\runner\Release"
; Visual C++ runtime, which a clean PC may not have. Override with /DCrtDir=...
#ifndef CrtDir
  #define CrtDir "C:\Program Files (x86)\Microsoft Visual Studio\2019\Community\VC\Redist\MSVC\14.29.30133\x64\Microsoft.VC142.CRT"
#endif

[Setup]
; Never change AppId: it is how an update finds the installed app.
AppId={{B7C1F4A2-5E9D-4C3B-9A61-2F8D7E4C1A90}
AppName={#AppName}
AppVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
; Per-user install, so the client needs no administrator password.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=CafeSetup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Excludes: "*.zip"; Flags: recursesubdirs createallsubdirs ignoreversion
Source: "{#CrtDir}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#CrtDir}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#CrtDir}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
