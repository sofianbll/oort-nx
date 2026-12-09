!macro NSIS_HOOK_POSTINSTALL
  ; The in-place update keeps files the new installer does not list.
  Delete "$INSTDIR\catalog.json"
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
  ; "Delete the application data" also removes the folder of the identifier used up to 0.6.2, which the first start
  ; of 0.6.3 copied and left as it was. Never during an update.
  ${If} $DeleteAppDataCheckboxState = 1
  ${AndIf} $UpdateMode <> 1
    SetShellVarContext current
    RmDir /r "$LOCALAPPDATA\io.github.sofianbll.oort-nx.desktop"
    RmDir /r "$APPDATA\io.github.sofianbll.oort-nx.desktop"
  ${EndIf}
!macroend
