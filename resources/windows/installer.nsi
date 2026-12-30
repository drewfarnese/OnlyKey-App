; NSIS packaging/install script
; Docs: http://nsis.sourceforge.net/Docs/Contents.html

!include LogicLib.nsh
!include nsDialogs.nsh

; --------------------------------
; Variables
; --------------------------------

!define dest "{{dest}}"
!define src "{{src}}"
!define name "{{name}}"
!define productName "{{productName}}"
!define version "{{version}}"
!define icon "{{icon}}"
!define setupIcon "{{setupIcon}}"
!define banner "{{banner}}"

!define exec "{{exec}}"

!define regkey "Software\${name}"
!define uninstkey "Software\Microsoft\Windows\CurrentVersion\Uninstall\${name}"

!define uninstaller "uninstall.exe"

; --------------------------------
; Installation
; --------------------------------

SetCompressor lzma

; Program Files and HKLM writes need an elevated token.
RequestExecutionLevel admin

Name "${name}"
Icon "${setupIcon}"
OutFile "${dest}"
InstallDir "$PROGRAMFILES\${name}"
InstallDirRegKey HKLM "${regkey}" ""

CRCCheck on
SilentInstall normal

XPStyle on
ShowInstDetails nevershow
AutoCloseWindow false
WindowIcon off

Caption "${productName} Setup"
; Don't add sub-captions to title bar
SubCaption 3 " "
SubCaption 4 " "

Page custom welcome
Page instfiles

Var Image
Var ImageHandle

Function .onInit

    ; Extract banner image for welcome page
    InitPluginsDir
    ReserveFile "${banner}"
    File /oname=$PLUGINSDIR\banner.bmp "${banner}"

FunctionEnd

; Custom welcome page
Function welcome

    nsDialogs::Create 1018
    
    ${NSD_CreateLabel} 185 1u 210 100% "Welcome to ${productName} version ${version} installer.$\r$\n$\r$\nClick install to begin."
    
    ${NSD_CreateBitmap} 0 0 170 210 ""
    Pop $Image
    ${NSD_SetImage} $Image $PLUGINSDIR\banner.bmp $ImageHandle

    nsDialogs::Show

    ${NSD_FreeImage} $ImageHandle

FunctionEnd

; --------------------------------
; Close a running install before files are copied.
;
; With the tray option on, closing the window leaves the app running. That
; process keeps Chromium DLLs such as d3dcompiler_47.dll mapped, and File then
; stops with Abort / Retry / Ignore. prepare-install.ps1 ends those processes
; and renames any file that is still mapped. SetOverwrite try is the backstop:
; a file that is still open is skipped instead of popping that dialog.
; --------------------------------

!macro PrepareInstallDirectory UN
Function ${UN}RunInstallScript
    Push $0
    Push $1

    InitPluginsDir
    StrCpy $1 "$OUTDIR"
    SetOutPath "$PLUGINSDIR"
    File "/oname=prepare-install.ps1" "{{prepareScript}}"
    ${If} $1 != ""
        SetOutPath "$1"
    ${EndIf}

    System::Call 'kernel32::SetEnvironmentVariable(t "ONLYKEY_INSTALL_DIR", t "$INSTDIR") i.r0'
    StrCpy $0 "$SYSDIR\WindowsPowerShell\v1.0\powershell.exe"
    ${IfNot} ${FileExists} "$0"
        StrCpy $0 "powershell.exe"
    ${EndIf}
    nsExec::ExecToLog /TIMEOUT=60000 '"$0" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$PLUGINSDIR\prepare-install.ps1"'
    Pop $0
    ${If} $0 != 0
        DetailPrint "Could not finish cleaning the previous install (preparing the folder returned $0). Setup will continue."
    ${EndIf}
    System::Call 'kernel32::SetEnvironmentVariable(t "ONLYKEY_INSTALL_DIR", p 0) i.r0'

    Pop $1
    Pop $0
FunctionEnd

Function ${UN}PrepareInstallDirectory
    DetailPrint "Closing ${productName} and removing the previous install..."
    System::Call 'kernel32::SetEnvironmentVariable(t "ONLYKEY_REMOVE_PENDING", p 0) i.r0'
    Call ${UN}RunInstallScript
FunctionEnd

Function ${UN}SweepPendingFiles
    DetailPrint "Removing files still held from the previous install..."
    System::Call 'kernel32::SetEnvironmentVariable(t "ONLYKEY_REMOVE_PENDING", t "1") i.r0'
    Call ${UN}RunInstallScript
    System::Call 'kernel32::SetEnvironmentVariable(t "ONLYKEY_REMOVE_PENDING", p 0) i.r0'
FunctionEnd
!macroend

!insertmacro PrepareInstallDirectory ""
!insertmacro PrepareInstallDirectory "un."

; Installation declarations
Section "Install"

    Call PrepareInstallDirectory

    WriteRegStr HKLM "${regkey}" "Install_Dir" "$INSTDIR"
    WriteRegStr HKLM "${uninstkey}" "DisplayName" "${name}"
    WriteRegStr HKLM "${uninstkey}" "DisplayIcon" '"$INSTDIR\icon.ico"'
    WriteRegStr HKLM "${uninstkey}" "UninstallString" '"$INSTDIR\${uninstaller}"'
    
    ; Second pass over anything the prepare script could not delete
    RMDir /r "$INSTDIR"
    
    SetOutPath $INSTDIR
    
    ; Include all files from /build directory
    ; try: never stop on a file that is still open. Locked files were renamed
    ; above, so this writes the new copy under the original name.
    ClearErrors
    SetOverwrite try
    File /r "${src}\*"
    ${If} ${Errors}
        DetailPrint "Some files are still in use. Quit ${productName} from the tray and run setup again if the new version does not start."
    ${EndIf}
    SetOverwrite on
    
    ; Create start menu shortcut
    CreateShortCut "$SMPROGRAMS\${name}.lnk" "$INSTDIR\${exec}" "" "$INSTDIR\icon.ico"
    
    WriteUninstaller "${uninstaller}"

    Call SweepPendingFiles

SectionEnd

; --------------------------------
; Uninstaller
; --------------------------------

ShowUninstDetails nevershow

UninstallCaption "Uninstall ${productName}"
UninstallText "Don't like ${productName} anymore? Hit uninstall button."
UninstallIcon "${icon}"

UninstPage custom un.confirm un.confirmOnLeave
UninstPage instfiles

Var RemoveAppDataCheckbox
Var RemoveAppDataCheckbox_State

; Custom uninstall confirm page
Function un.confirm

    nsDialogs::Create 1018
    
    ${NSD_CreateLabel} 1u 1u 100% 24u "If you really want to remove ${productName} from your computer press uninstall button."

    ${NSD_CreateCheckbox} 1u 35u 100% 10u "Remove also my ${productName} personal data"
    Pop $RemoveAppDataCheckbox

    nsDialogs::Show

FunctionEnd

Function un.confirmOnLeave
    
    ; Save checkbox state on page leave
    ${NSD_GetState} $RemoveAppDataCheckbox $RemoveAppDataCheckbox_State

FunctionEnd

; Uninstall declarations
Section "Uninstall"

    Call un.PrepareInstallDirectory

    DeleteRegKey HKLM "${uninstkey}"
    DeleteRegKey HKLM "${regkey}"
    
    Delete "$SMPROGRAMS\${name}.lnk"
    
    ; Remove whole directory from Program Files
    RMDir /r "$INSTDIR"
    Call un.SweepPendingFiles
    
    ; Remove also appData directory generated by your app if user checked
    ; this option (Electron keeps userData in the roaming AppData folder)
    ${If} $RemoveAppDataCheckbox_State == ${BST_CHECKED}
        RMDir /r "$APPDATA\${name}"
    ${EndIf}
    
SectionEnd