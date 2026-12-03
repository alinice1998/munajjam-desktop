; =====================================================================
; Inno Setup Cumulative Patch Script for Munajjam Quran Alignment Desktop
; مثبت التحديث التراكمي الشامل لمنصة منجم للتزمين القرآني — الإصدار 1.0.3
; =====================================================================
; Updates any full embedded-Python installation (v1.0.0, v1.0.1, v1.0.2).
; AI models, python_runtime, Quran data, user settings and saved projects
; are NOT overwritten or included in this patch payload.

#define MyAppName "منجم - التزمين القرآني الذكي (تحديث)"
#define MyAppNameEn "Munajjam Quran Alignment"
#define MyAppVersion "1.0.3"
#define MyAppPublisher "علي ملص (Itqan Projects)"
#define MyAppURL "https://github.com/alinice1998/munajjam-desktop"
#define MyAppExeName "munajjam_desktop.exe"

[Setup]
; نفس AppId للنسخة الكاملة للتعرف التلقائي على مجلد التثبيت الحالي
AppId={{D37F881A-6A34-4C21-B4B2-12499FFB4391}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}

; التعرف على مجلد التثبيت السابق مع إتاحة تأكيده أو اختياره يدوياً
DefaultDirName={autopf}\{#MyAppNameEn}
UsePreviousAppDir=yes
DisableDirPage=no
DisableProgramGroupPage=yes
DirExistsWarning=no

; عدم إنشاء سجل إزالة مستقل حتى لا يتكرر البرنامج في لوحة التحكم
Uninstallable=no
CreateUninstallRegKey=no

; المظهر والأيقونة
SetupIconFile=windows\runner\resources\app_icon.ico
WizardStyle=modern
InfoBeforeFile=patch_notes.txt

; إعدادات حزمة الإخراج والضغط
OutputDir=..\installer_output
OutputBaseFilename=Munajjam_Desktop_Patch_v{#MyAppVersion}
Compression=lzma2/max
SolidCompression=yes

; معلومات النسخة
VersionInfoVersion=1.0.3.4
VersionInfoCompany=علي ملص - Itqan Projects
VersionInfoDescription=تحديث تراكمي شامل لمنصة منجم للتزمين القرآني الذكي
VersionInfoCopyright=Copyright (C) 2026 Ali Mallas (علي ملص). All rights reserved.
VersionInfoProductName=منجم - التزمين القرآني الذكي
VersionInfoProductVersion=1.0.3

; الصلاحيات والتوافق وإغلاق النسخة المفتوحة
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
arabic.InvalidInstall=اختر مجلد تثبيت منجم الحالي الذي يحتوي على munajjam_desktop.exe وmunajjam_server.py ومجلد python_runtime. هذا تحديث للنسخة الكاملة وليس تثبيتاً مستقلاً.
english.InvalidInstall=Select your existing Munajjam installation containing munajjam_desktop.exe, munajjam_server.py and python_runtime. This update requires a full embedded-Python installation.
arabic.FrozenBackend=تحتوي هذه النسخة على خادم تنفيذي مستقل (munajjam_server.exe). هذا الباتش مخصص للنسخ التي تعتمد على python_runtime؛ تحديث ملفات بايثون وحدها لن يحدّث الخادم التنفيذي المجمّع.
english.FrozenBackend=This installation contains a standalone server executable (munajjam_server.exe). This patch supports embedded-Python releases; Python source updates cannot update a compiled server binary.

[Messages]
arabic.WelcomeLabel1=مرحباً بك في التحديث الشامل لمنصة منجم (الإصدار {#MyAppVersion})
arabic.WelcomeLabel2=يقوم هذا الباتش التراكمي بتحديث واجهة منجم ومحرك التزمين وخادم الذكاء الاصطناعي بجميع التحسينات والميزات الجديدة على نسختك الحالية دون المساس بنماذج الذكاء الاصطناعي أو مشاريعك المحفوظة.
english.WelcomeLabel1=Welcome to Munajjam Cumulative Update (v{#MyAppVersion})
english.WelcomeLabel2=This cumulative patch updates Munajjam Desktop, the alignment engine, and the local server with all latest features and fixes while preserving your AI models, settings, and saved projects.

[InstallDelete]
; مسح ملفات الكاش القديمة لبايثون لضمان تحميل السكربتات المحدثة فوراً
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\hybrid_aligner\__pycache__"

[Files]
; 1. ملفات واجهة البرنامج المحدثة بالكامل (Flutter Release)
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; 2. سكربتات الخادم ومحرك التزمين المحدثة (Backend, Marqoom Metadata & Hybrid Aligner)
Source: "..\munajjam_server.py"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\quran_metadata.py"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\neural_aligner.py"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\hybrid_aligner\*"; DestDir: "{app}\hybrid_aligner"; Excludes: "__pycache__, *.pyc, tests, tests\*"; Flags: ignoreversion recursesubdirs createallsubdirs

; 3. أداة FFmpeg لضمان عمل استخراج الموجة الصوتية الحقيقية والكاش على جميع النسخ
Source: "..\ffmpeg.exe"; DestDir: "{app}"; Flags: ignoreversion

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,منجم - التزمين القرآني الذكي}"; Flags: nowait postinstall skipifsilent

[Code]
function InstallationError: String;
var
  InstallDir: String;
  HasServerScript: Boolean;
begin
  InstallDir := WizardDirValue;
  Result := '';
  HasServerScript := FileExists(InstallDir + '\munajjam_server.py') or
                     FileExists(InstallDir + '\backend\munajjam_server.py');

  if not FileExists(InstallDir + '\{#MyAppExeName}') or
     not FileExists(InstallDir + '\python_runtime\pythonw.exe') or
     not HasServerScript then
    Result := CustomMessage('InvalidInstall')
  else if FileExists(InstallDir + '\backend\munajjam_server.exe') or
          FileExists(InstallDir + '\munajjam_server.exe') then
    Result := CustomMessage('FrozenBackend');
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  ErrorMessage: String;
begin
  Result := True;
  if CurPageID = wpSelectDir then begin
    ErrorMessage := InstallationError;
    if ErrorMessage <> '' then begin
      SuppressibleMsgBox(ErrorMessage, mbError, MB_OK, IDOK);
      Result := False;
    end;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := InstallationError;
end;
