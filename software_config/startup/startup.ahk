#Requires AutoHotkey v2.0
#SingleInstance Force
SetWorkingDir A_ScriptDir

; 记录最近关闭的资源管理器标签路径（栈，后进先出），用于 Ctrl+Shift+T 恢复
global ClosedTabs := []

; 自动以管理员身份运行（操作任务管理器等需要管理员权限）
if !A_IsAdmin {
    try {
        if A_IsCompiled
            Run('*RunAs "' A_ScriptFullPath '" /restart')
        else
            Run('*RunAs "' A_AhkPath '" /restart "' A_ScriptFullPath '"')
    }
    ExitApp()
}

; Win+E: 在现有窗口创建新标签，或打开新窗口
#e:: {
    explorerHwnd := WinExist("ahk_class CabinetWClass")
    if (explorerHwnd) {
        WinActivate("ahk_id " explorerHwnd)
        Sleep(100)
        Send("^t")
    } else {
        Run("explorer.exe")
    }
}

; Ctrl+PgUp: 切换到左边的标签
^PgUp:: {
    activeClass := WinGetClass("A")
    if (activeClass = "CabinetWClass") {
        Send("^+{Tab}")
    } else {
        Send("^{PgUp}")
    }
}

; Ctrl+PgDn: 切换到右边的标签
^PgDn:: {
    activeClass := WinGetClass("A")
    if (activeClass = "CabinetWClass") {
        Send("^{Tab}")
    } else {
        Send("^{PgDn}")
    }
}

; Ctrl+Shift+B: 在资源管理器或桌面创建新文本文档
^+b:: {
    WinClass := WinGetClass("A")

    if (WinClass == "Progman" || WinClass == "WorkerW" || WinClass == "CabinetWClass" || WinClass == "ExploreWClass") {
        if (WinClass == "Progman" || WinClass == "WorkerW") {
            CurrentPath := A_Desktop
        } else {
            CurrentPath := ""
            ClipboardBackup := ClipboardAll()
            A_Clipboard := ""

            try {
                Send("!d")
                Sleep(50)
                Send("^c")

                if ClipWait(1) {
                    CurrentPath := A_Clipboard
                }

                Send("{Escape}")
                Sleep(50)
            } catch {
            }

            A_Clipboard := ClipboardBackup

            if (CurrentPath == "") {
                try {
                    for window in ComObject("Shell.Application").Windows {
                        if (window.HWND == WinGetID("A")) {
                            CurrentPath := window.Document.Folder.Self.Path
                            break
                        }
                    }
                } catch {
                    CurrentPath := A_Desktop
                }
            }
        }

        Counter := 1
        loop {
            FileName := "新建文本文档"
            if (Counter > 1)
                FileName .= " (" . Counter . ")"
            FileName .= ".txt"

            FullPath := CurrentPath . "\" . FileName

            if (!FileExist(FullPath))
                break

            Counter++
        }

        try {
            FileAppend("", FullPath)
            ToolTip("已创建文件: " . FileName)
            SetTimer(() => ToolTip(), -2000)
        } catch Error as err {
            ToolTip("创建文件失败: " . err.message)
            SetTimer(() => ToolTip(), -3000)
        }
    }
}

; 核心映射：右 Alt → Menu 键
RAlt::AppsKey

;_________________________________________________________
; 以下热键仅在资源管理器窗口中生效

CountExplorerWindows() {
    shell := ComObject("Shell.Application")
    return shell.Windows.Count
}

; 通过地址栏读取当前激活标签的文件夹路径
; （Win11 多标签共用同一 HWND，无法用 COM 按 HWND 区分激活标签，必须走地址栏）
GetActiveExplorerPath() {
    path := ""
    clipSaved := ClipboardAll()
    A_Clipboard := ""
    try {
        Send("!d")
        Sleep(60)
        Send("^c")
        if ClipWait(0.5)
            path := A_Clipboard
        Send("{Escape}")
        Sleep(30)
    }
    A_Clipboard := clipSaved
    return path
}

#HotIf WinActive("ahk_class CabinetWClass")

; Ctrl+W: 保留最后一个资源管理器窗口
$^w:: {
    if CountExplorerWindows() <= 1 {
        ToolTip("这是最后一个资源管理器窗口，已阻止关闭`n按 Alt+F4 可强制关闭")
        SetTimer(() => ToolTip(), -2000)
        return
    }
    ; 关闭前记录当前激活标签路径，供 Ctrl+Shift+T 恢复
    path := GetActiveExplorerPath()
    if (path != "")
        ClosedTabs.Push(path)
    Suspend(true)
    Send("^w")
    Sleep(50)
    Suspend(false)
}

; Ctrl+Shift+T: 在新标签页恢复最近关闭的标签
^+t:: {
    if (ClosedTabs.Length < 1) {
        ToolTip("没有可恢复的标签")
        SetTimer(() => ToolTip(), -1500)
        return
    }
    path := ClosedTabs.Pop()

    Send("^t")
    Sleep(300)

    Send("!d")
    Sleep(150)

    clipSaved := A_Clipboard
    A_Clipboard := path
    Send("^v")
    Sleep(50)
    Send("{Enter}")

    Sleep(100)
    A_Clipboard := clipSaved
}

; Alt+F4: 关闭资源管理器窗口前弹出确认对话框（关闭整个窗口，包括所有标签）
!F4:: {
    result := MsgBox("确定要关闭此资源管理器窗口吗？", "关闭确认", "OKCancel Icon?")
    if (result = "OK") {
        hwnd := WinGetID("A")
        loop {
            if !WinExist("ahk_id " hwnd)
                break
            WinClose("ahk_id " hwnd)
            Sleep(50)
        }
    }
}

; 获取当前焦点控件的窗口类名（Win11 新版资源管理器的地址栏是 XAML 控件，
; 焦点落在 InputSiteWindowClass 上，不是旧版的 Edit 控件）
GetFocusedClass() {
    fg := WinGetID("A")
    tid := DllCall("GetWindowThreadProcessId", "ptr", fg, "ptr", 0, "uint")
    gti := Buffer(8 + 6 * A_PtrSize + 16, 0)
    NumPut("uint", gti.Size, gti, 0)
    if !DllCall("GetGUIThreadInfo", "uint", tid, "ptr", gti, "int")
        return ""
    hwndFocus := NumGet(gti, 8 + A_PtrSize, "ptr")
    if !hwndFocus
        return ""
    buf := Buffer(256, 0)
    DllCall("GetClassNameW", "ptr", hwndFocus, "ptr", buf, "int", 256)
    return StrGet(buf, "UTF-16")
}

; Alt+Enter: 地址栏选中状态下，在新标签页打开当前路径
; 仅当地址栏获得焦点时才拦截，否则透传给系统显示文件属性
$!Enter:: {
    ; 等 Alt 抬起，否则后续 Send 的 ^a / ^t 会与仍按住的 Alt 组合成 Alt+Ctrl+...
    KeyWait("Alt")

    focusedClass := GetFocusedClass()
    ; 新版资源管理器地址栏：XAML InputSite 窗口；旧版：Edit 控件
    isAddressBarHost := (focusedClass = "InputSiteWindowClass")
        || InStr(focusedClass, "InputSite")
        || InStr(focusedClass, "DesktopChildSiteBridge")
        || (focusedClass ~= "i)^Edit")

    if !isAddressBarHost {
        Suspend(true)
        Send("!{Enter}")
        Suspend(false)
        return
    }

    clipSaved := ClipboardAll()
    A_Clipboard := ""

    Send("^a")
    Sleep(50)
    Send("^c")

    ; 地址栏、搜索框、重命名框都可能是这个输入宿主窗口，
    ; 用复制出的内容是否为真实存在的路径来区分
    if !ClipWait(1) {
        A_Clipboard := clipSaved
        Suspend(true)
        Send("!{Enter}")
        Suspend(false)
        return
    }
    path := Trim(A_Clipboard, " `t`r`n")

    if !(DirExist(path) || FileExist(path)) {
        A_Clipboard := clipSaved
        Suspend(true)
        Send("!{Enter}")
        Suspend(false)
        return
    }

    Send("{Escape}")
    Sleep(100)

    Send("^t")
    Sleep(300)

    Send("^l")
    Sleep(150)
    A_Clipboard := path
    Send("^v")
    Sleep(50)
    Send("{Enter}")

    Sleep(100)
    A_Clipboard := clipSaved
}

#HotIf

;_________________________________________________________
; 以下热键仅在 Chrome 浏览器中生效

#HotIf WinActive("ahk_exe chrome.exe")

; Alt+F4: 关闭 Chrome 窗口前弹出确认对话框
!F4:: {
    result := MsgBox("确定要关闭 Chrome 浏览器吗？", "关闭确认", "OKCancel Icon?")
    if (result = "OK") {
        WinClose("A")
    }
}

#HotIf
