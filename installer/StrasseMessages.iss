#define MyAppName "StrasseMessages"
#ifndef AppVersion
  #define AppVersion "1.0.3"
#endif

[Setup]
AppId={{8E2BF00D-9F36-4A84-B7BD-6B8434DFF1C2}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppVerName={#MyAppName} {#AppVersion}
AppPublisher=Pyramid888
DefaultDirName={localappdata}\Programs\StrasseMessages
DefaultGroupName=StrasseMessages
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
UninstallDisplayName=StrasseMessages
UninstallDisplayIcon={app}\bulle.exe
OutputDir=..\build\installer
OutputBaseFilename=StrasseMessages-Windows-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Créer un raccourci sur le Bureau"; GroupDescription: "Raccourcis supplémentaires :"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\build\phone-bridge\*"; DestDir: "{app}\phone-bridge"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\StrasseMessages"; Filename: "{app}\bulle.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\StrasseMessages"; Filename: "{app}\bulle.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\bulle.exe"; Description: "Lancer StrasseMessages"; WorkingDir: "{app}"; Flags: postinstall nowait skipifsilent
