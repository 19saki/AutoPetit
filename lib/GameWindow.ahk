#Requires AutoHotkey v2.0

class GameWindow {
    static ProcessName := "PetitPlanet.exe"
    static ExpectedTitle := "星布谷地"

    static Find() {
        return WinExist("ahk_exe " this.ProcessName)
    }

    ; 游戏是否为前台窗口（不是本 GUI）
    static IsFocused() {
        hwnd := this.Find()
        return hwnd && WinActive("ahk_id " hwnd)
    }

    static GetInfo() {
        hwnd := this.Find()
        if !hwnd {
            return {
                found: false, hwnd: 0, title: "", class: "", process: this.ProcessName,
                x: 0, y: 0, w: 0, h: 0, clientX: 0, clientY: 0, clientW: 0, clientH: 0
            }
        }
        title := WinGetTitle(hwnd)
        cls := WinGetClass(hwnd)
        WinGetPos(&x, &y, &w, &h, hwnd)
        WinGetClientPos(&cx, &cy, &cw, &ch, hwnd)
        ; 无客户区/过小窗不当作可识别游戏（避免幽灵进程窗触发截图与输入）
        if cw < 640 || ch < 360 {
            return {
                found: false, hwnd: 0, title: title, class: cls, process: this.ProcessName,
                x: 0, y: 0, w: 0, h: 0, clientX: 0, clientY: 0, clientW: 0, clientH: 0
            }
        }
        return {
            found: true, hwnd: hwnd, title: title, class: cls, process: this.ProcessName,
            x: x, y: y, w: w, h: h, clientX: cx, clientY: cy, clientW: cw, clientH: ch
        }
    }

    static CaptureClient(destPath) {
        info := this.GetInfo()
        if !info.found || info.clientW <= 0 || info.clientH <= 0
            return false
        SplitPath(destPath, , &dir)
        if dir
            DirCreate(dir)
        return ScreenCapture.SaveRect(info.clientX, info.clientY, info.clientW, info.clientH, destPath)
    }
}
