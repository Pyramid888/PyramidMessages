#define MyAppName "PyramidMessages"
#ifndef AppVersion
  #define AppVersion "1.0.2"
#endif

[Setup]
AppId={{8E2BF00D-9F36-4A84-B7BD-6B8434DFF1C2}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppVerName={#MyAppName} {#AppVersion}
AppPublisher=Pyramid888
DefaultDirName={localappdata}\Programs\PyramidMessages
DefaultGroupName=PyramidMessages
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
UninstallDisplayName=PyramidMessages
UninstallDisplayIcon={app}\bulle.exe
OutputDir=..\build\installer
OutputBaseFilename=PyramidMessages-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
SetupIconFile=..\windows\runner\resources\app_icon.ico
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
Name: "{autoprograms}\PyramidMessages"; Filename: "{app}\bulle.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\PyramidMessages"; Filename: "{app}\bulle.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\bulle.exe"; Description: "Lancer PyramidMessages"; WorkingDir: "{app}"; Flags: postinstall nowait skipifsilent
