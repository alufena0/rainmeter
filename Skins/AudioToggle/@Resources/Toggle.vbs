' Launch ToggleAudio.ps1 once, hidden and without opening a console window.
' Accepted modes: toggle | query
Option Explicit

Dim fso, shell, scriptFolder, psScript, mode, command
Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")

scriptFolder = fso.GetParentFolderName(WScript.ScriptFullName)
psScript = scriptFolder & "\ToggleAudio.ps1"

mode = "toggle"
If WScript.Arguments.Count > 0 Then mode = LCase(WScript.Arguments(0))
If mode <> "toggle" And mode <> "query" Then mode = "toggle"

command = "powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File " & _
          Chr(34) & psScript & Chr(34) & " -Mode " & mode

' 0 = hidden window; False = do not wait for PowerShell to finish.
shell.Run command, 0, False
