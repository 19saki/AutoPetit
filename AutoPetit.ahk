#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

try DllCall("user32\SetProcessDpiAwarenessContext", "ptr", -4)
CoordMode "Pixel", "Screen"
CoordMode "Mouse", "Screen"
SendMode "Input"

#Include lib\Promise.ahk
#Include lib\ComVar.ahk
#Include lib\WebView2\WebView2.ahk
#Include lib\ScreenCapture.ahk
#Include lib\GameWindow.ahk
#Include lib\IconSearch.ahk
#Include lib\HungerSearch.ahk
#Include lib\PickupSearch.ahk
#Include lib\AppConfig.ahk
#Include lib\RegionOverlay.ahk

app := PreviewApp()
app.Start()
^!q::app.EmergencyStop()
^!s::app.ToggleMaster()

class PreviewApp {
    gui := 0
    wvc := 0
    wv := 0
    uiReady := false
    mode := "compact"
    docked := false
    fullX := 0
    fullY := 0
    fullW := 420
    fullH := 640
    compactX := -1
    compactY := -1
    compactW := 160
    compactH := 500
    lastInfo := 0
    onScan := ""
    onF := ""
    onEat := ""
    onPush := ""
    onDrag := ""
    onResize := ""
    busy := false
    seenBug := false
    seenFish := false
    seenTide := false
    pickupVisible := false
    lastPickupPct := 0
    lastActionTick := 0
    lmbDown := false
    fPhase := "idle"
    fPhaseStart := 0
    fDown := false
    fSource := ""
    zDown := false
    iconBox := ""
    eatBox := ""
    lastStatus := "正在查找…"
    lastAction := "待命"
    lastTitle := "—"
    lastProcess := "—"
    lastSize := "—"
    lastBug := { text: "—", tone: "mute", pct: 0 }
    lastFish := { text: "—", tone: "mute", pct: 0 }
    lastTide := { text: "—", tone: "mute", pct: 0 }
    lastHunger := { text: "—", tone: "mute", pct: 0 }
    lastPickup := { text: "—", tone: "mute", pct: 0 }
    lastPreview := ""
    dragActive := false
    dragOffX := 0
    dragOffY := 0
    resizeActive := false
    resizeEdge := ""
    resizeStartX := 0
    resizeStartY := 0
    resizeOrigX := 0
    resizeOrigY := 0
    resizeOrigW := 0
    resizeOrigH := 0

    Start() {
        if !ScreenCapture.Startup() {
            MsgBox("GDI+ 初始化失败，无法截图。", "AutoPetit", "Iconx")
            ExitApp
        }
        this.iconBox := DashedOverlay(7, 0xC1, 0xFF)
        this.eatBox := DashedOverlay(0xFF, 0x90, 0x20)
        AppConfig.Load()
        this.compactW := AppConfig.CompactFixedW
        this.compactH := AppConfig.CompactFixedH
        this.compactX := AppConfig.UiCompactX
        this.compactY := AppConfig.UiCompactY
        this.fullW := AppConfig.UiSettingsW
        this.fullH := AppConfig.UiSettingsH
        this.fullX := AppConfig.UiSettingsX
        this.fullY := AppConfig.UiSettingsY
        if !this.InitWebUi()
            ExitApp
        this.SetupTray()
        IconSearch.Warmup()
        HungerSearch.Warmup()
        PickupSearch.Warmup()
        this.onScan := this.Refresh.Bind(this)
        this.onF := this.TickF.Bind(this)
        this.onEat := this.TickEat.Bind(this)
        this.onPush := this.PushFields.Bind(this)
        this.Refresh()
        SetTimer(this.onScan, AppConfig.ScanIntervalMs)
        SetTimer(this.onF, 10)
        SetTimer(this.onEat, AppConfig.EatScanMs)
        SetTimer(this.onPush, 200)
        if AppConfig.UiMode = "docked" || AppConfig.UiDocked
            this.EnterDock(false)
        else if AppConfig.UiMode = "settings"
            this.EnterSettings(false)
        else
            this.EnterCompact(false)
    }

    InitWebUi() {
        loader := A_ScriptDir "\lib\WebView2\" (A_PtrSize * 8) "bit\WebView2Loader.dll"
        if !FileExist(loader) {
            MsgBox("缺少 WebView2Loader.dll：`n" loader, "AutoPetit", "Iconx")
            return false
        }
        runtimeOk := false
        for root in [EnvGet("ProgramFiles(x86)"), EnvGet("LocalAppData")] {
            loop files root "\Microsoft\EdgeWebView\Application\*", "D" {
                runtimeOk := true
                break
            }
            if runtimeOk
                break
        }
        if !runtimeOk {
            MsgBox("未检测到 WebView2 Runtime。`n请安装 Microsoft Edge WebView2 运行时后重试：`nhttps://developer.microsoft.com/microsoft-edge/webview2/", "AutoPetit", "Iconx")
            return false
        }
        g := Gui("+AlwaysOnTop -Caption +Border +ToolWindow -DPIScale")
        g.BackColor := "F5EFD9"
        g.OnEvent("Close", (*) => this.Exit())
        g.OnEvent("Size", (*) => this.OnGuiSize())
        this.gui := g
        w := AppConfig.CompactFixedW, h := AppConfig.CompactFixedH
        this.compactW := w, this.compactH := h
        showOpt := "w" w " h" h
        if this.compactX >= 0 && this.compactY >= 0
            showOpt .= " x" this.compactX " y" this.compactY
        g.Show(showOpt)
        this.mode := "compact"
        this.ApplyCompactSize()
        try {
            this.wvc := WebView2.CreateControllerAsync(g.Hwnd, 0, A_ScriptDir "\webview-data", "", loader).await2()
        } catch as e {
            MsgBox("初始化 WebView2 失败：`n" e.Message "`n请确认已安装 WebView2 Runtime。`nhttps://developer.microsoft.com/microsoft-edge/webview2/", "AutoPetit", "Iconx")
            return false
        }
        this.wv := this.wvc.CoreWebView2
        try this.wv.Settings.AreDefaultContextMenusEnabled := false
        try this.wv.Settings.IsStatusBarEnabled := false
        this.wv.SetVirtualHostNameToFolderMapping("app.autopetit", A_ScriptDir, 1)
        this.wv.add_WebMessageReceived(this.OnWebMessage.Bind(this))
        this.wv.Navigate("https://app.autopetit/ui/index.html")
        this.FillWebView()
        return true
    }

    FillWebView() {
        if !this.wvc
            return
        try this.wvc.Fill()
        try this.wvc.IsVisible := true
    }

    OnGuiSize(*) {
        this.FillWebView()
        if this.resizeActive || this.dragActive
            return
        if this.mode = "settings"
            this.RememberSettingsPos(true)
        else if this.mode = "compact" {
            this.ApplyCompactSize()
            this.RememberCompactPos(true)
        }
    }

    ApplyCompactSize() {
        w := AppConfig.CompactFixedW, h := AppConfig.CompactFixedH
        this.compactW := w, this.compactH := h
        WinGetPos(&x, &y, &cw, &ch, this.gui.Hwnd)
        if cw != w || ch != h {
            WinMove(x, y, w, h, this.gui.Hwnd)
            this.FillWebView()
            try this.wvc.NotifyParentWindowPositionChanged()
        }
    }

    RememberSettingsPos(save := false) {
        if this.mode != "settings"
            return
        WinGetPos(&x, &y, &w, &h, this.gui.Hwnd)
        w := AppConfig.ClampSize(w, 400, 900, 420)
        h := AppConfig.ClampSize(h, 400, 1000, 640)
        this.fullX := x, this.fullY := y, this.fullW := w, this.fullH := h
        if save {
            AppConfig.UiSettingsX := x, AppConfig.UiSettingsY := y
            AppConfig.UiSettingsW := w, AppConfig.UiSettingsH := h
            AppConfig.Save()
        }
    }

    RememberCompactPos(save := false) {
        if this.mode != "compact"
            return
        WinGetPos(&x, &y, , , this.gui.Hwnd)
        this.compactX := x, this.compactY := y
        this.compactW := AppConfig.CompactFixedW
        this.compactH := AppConfig.CompactFixedH
        if save {
            AppConfig.UiCompactX := x, AppConfig.UiCompactY := y
            AppConfig.UiCompactW := AppConfig.CompactFixedW
            AppConfig.UiCompactH := AppConfig.CompactFixedH
            AppConfig.Save()
        }
    }

    PostJson(obj) {
        if !this.wv
            return
        try this.wv.PostWebMessageAsJson(this.JsonDump(obj))
    }

    JsonDump(v) {
        if v is String {
            s := StrReplace(v, "\", "\\")
            s := StrReplace(s, '"', '\"')
            s := StrReplace(s, "`n", "\n")
            s := StrReplace(s, "`r", "")
            s := StrReplace(s, "`t", "\t")
            return '"' s '"'
        }
        if v is Number
            return String(v)
        if v is Array {
            parts := []
            for x in v
                parts.Push(this.JsonDump(x))
            return "[" StrJoin(parts, ",") "]"
        }
        if IsObject(v) {
            parts := []
            for k, x in v.OwnProps()
                parts.Push(this.JsonDump(String(k)) ":" this.JsonDump(x))
            return "{" StrJoin(parts, ",") "}"
        }
        return 'null'
    }

    OnWebMessage(sender, args) {
        msg := ""
        try msg := args.TryGetWebMessageAsString()
        if msg = ""
            return
        this.HandleUiMessage(msg)
    }

    HandleUiMessage(msg) {
        if msg = "ready|" || msg = "ready" {
            this.uiReady := true
            this.PushConfig()
            this.PushFields()
            this.PostJson({ cmd: "layout", mode: this.mode })
            if this.mode = "settings" && AppConfig.UiLastTab != ""
                this.PostJson({ cmd: "tab", page: AppConfig.UiLastTab })
            return
        }
        if SubStr(msg, 1, 4) = "set|" {
            rest := SubStr(msg, 5)
            p := InStr(rest, "|")
            if !p
                return
            key := SubStr(rest, 1, p - 1)
            val := SubStr(rest, p + 1)
            oldScan := AppConfig.ScanIntervalMs
            oldEat := AppConfig.EatScanMs
            AppConfig.SetFromUi(key, val)
            if key = "ScanIntervalMs" && AppConfig.ScanIntervalMs != oldScan && this.onScan
                SetTimer(this.onScan, AppConfig.ScanIntervalMs)
            if key = "EatScanMs" && AppConfig.EatScanMs != oldEat && this.onEat
                SetTimer(this.onEat, AppConfig.EatScanMs)
            if key = "MasterEnabled" && !AppConfig.MasterEnabled {
                this.ReleaseF()
                this.ReleaseLMB()
                this.fPhase := "idle"
                this.fSource := ""
                this.lastAction := "总开关已关闭，已暂停按键"
            }
            this.UpdateOverlay()
            this.PushConfig()
            this.PushFields()
            return
        }
        if SubStr(msg, 1, 4) = "cmd|" {
            cmd := SubStr(msg, 5)
            switch cmd {
                case "capture": this.Capture()
                case "openCaptures": this.OpenCaptures()
                case "refresh": this.Refresh()
                case "stop", "close": this.Exit()
                case "min": this.HideToTray()
                case "drag": this.DragWindow()
                case "dock": this.EnterDock()
                case "undock": this.ExitDock()
                case "settings": this.EnterSettings()
                case "compact", "sidebar", "expand": this.EnterCompact()
                case "toggleMaster": this.ToggleMaster()
                default:
                    if SubStr(cmd, 1, 4) = "tab|" {
                        AppConfig.UiLastTab := SubStr(cmd, 5)
                        AppConfig.Save()
                    } else if SubStr(cmd, 1, 7) = "resize|" {
                        this.StartResize(SubStr(cmd, 8))
                    }
            }
        }
    }

    DragWindow() {
        if this.dragActive || this.resizeActive
            return
        if !GetKeyState("LButton", "P")
            return
        DllCall("user32\ReleaseCapture")
        WinGetPos(&wx, &wy, , , this.gui.Hwnd)
        CoordMode "Mouse", "Screen"
        MouseGetPos(&mx, &my)
        this.dragOffX := mx - wx
        this.dragOffY := my - wy
        this.dragActive := true
        if !this.onDrag
            this.onDrag := this.TickDrag.Bind(this)
        SetTimer(this.onDrag, 10)
    }

    TickDrag(*) {
        if !this.dragActive {
            if this.onDrag
                SetTimer(this.onDrag, 0)
            return
        }
        if !GetKeyState("LButton", "P") {
            this.EndDrag()
            return
        }
        CoordMode "Mouse", "Screen"
        MouseGetPos(&mx, &my)
        nx := mx - this.dragOffX
        ny := my - this.dragOffY
        if this.mode = "docked" {
            sw := A_ScreenWidth, sh := A_ScreenHeight
            WinGetPos(, , &pw, &ph, this.gui.Hwnd)
            nx := (nx + pw / 2 > sw / 2) ? (sw - pw - 2) : 2
            ny := Max(0, Min(ny, sh - ph))
        }
        WinMove(nx, ny, , , this.gui.Hwnd)
        try this.wvc.NotifyParentWindowPositionChanged()
    }

    EndDrag() {
        this.dragActive := false
        if this.onDrag
            SetTimer(this.onDrag, 0)
        try this.wvc.NotifyParentWindowPositionChanged()
        if this.mode = "docked" {
            WinGetPos(&x, &y, , , this.gui.Hwnd)
            AppConfig.UiPeekY := y
            sw := A_ScreenWidth, pw := 24
            nx := (x + 15 > sw / 2) ? (sw - pw - 2) : 2
            WinMove(nx, y, pw, , this.gui.Hwnd)
            try this.wvc.NotifyParentWindowPositionChanged()
            AppConfig.Save()
        } else if this.mode = "compact"
            this.RememberCompactPos(true)
        else if this.mode = "settings"
            this.RememberSettingsPos(true)
    }

    StartResize(edge) {
        if this.resizeActive || this.dragActive || this.mode = "docked" || this.mode = "compact"
            return
        if !GetKeyState("LButton", "P")
            return
        DllCall("user32\ReleaseCapture")
        WinGetPos(&x, &y, &w, &h, this.gui.Hwnd)
        CoordMode "Mouse", "Screen"
        MouseGetPos(&mx, &my)
        this.resizeEdge := edge
        this.resizeStartX := mx, this.resizeStartY := my
        this.resizeOrigX := x, this.resizeOrigY := y
        this.resizeOrigW := w, this.resizeOrigH := h
        this.resizeActive := true
        if !this.onResize
            this.onResize := this.TickResize.Bind(this)
        SetTimer(this.onResize, 10)
    }

    TickResize(*) {
        if !this.resizeActive {
            if this.onResize
                SetTimer(this.onResize, 0)
            return
        }
        if !GetKeyState("LButton", "P") {
            this.EndResize()
            return
        }
        CoordMode "Mouse", "Screen"
        MouseGetPos(&mx, &my)
        dx := mx - this.resizeStartX, dy := my - this.resizeStartY
        x := this.resizeOrigX, y := this.resizeOrigY
        w := this.resizeOrigW, h := this.resizeOrigH
        edge := this.resizeEdge
        if InStr(edge, "e")
            w := this.resizeOrigW + dx
        if InStr(edge, "s")
            h := this.resizeOrigH + dy
        if InStr(edge, "w") {
            w := this.resizeOrigW - dx
            x := this.resizeOrigX + dx
        }
        if InStr(edge, "n") {
            h := this.resizeOrigH - dy
            y := this.resizeOrigY + dy
        }
        if this.mode = "compact" {
            minW := 160, maxW := 420, minH := 240, maxH := 720
        } else {
            minW := 400, maxW := 900, minH := 400, maxH := 1000
        }
        if w < minW {
            if InStr(edge, "w")
                x -= (minW - w)
            w := minW
        }
        if w > maxW {
            if InStr(edge, "w")
                x += (w - maxW)
            w := maxW
        }
        if h < minH {
            if InStr(edge, "n")
                y -= (minH - h)
            h := minH
        }
        if h > maxH {
            if InStr(edge, "n")
                y += (h - maxH)
            h := maxH
        }
        WinMove(x, y, w, h, this.gui.Hwnd)
        this.FillWebView()
        try this.wvc.NotifyParentWindowPositionChanged()
    }

    EndResize() {
        this.resizeActive := false
        if this.onResize
            SetTimer(this.onResize, 0)
        this.FillWebView()
        try this.wvc.NotifyParentWindowPositionChanged()
        if this.mode = "compact"
            this.RememberCompactPos(true)
        else if this.mode = "settings"
            this.RememberSettingsPos(true)
    }

    ToggleMaster(*) {
        AppConfig.SetMasterEnabled(!AppConfig.MasterEnabled)
        if !AppConfig.MasterEnabled {
            this.ReleaseF()
            this.ReleaseLMB()
            this.fPhase := "idle"
            this.fSource := ""
            this.lastAction := "总开关已关闭，已暂停按键"
        } else
            this.lastAction := "总开关已开启"
        this.RefreshTray()
        this.PushConfig()
        this.PushFields()
    }

    EnterCompact(saveSettings := true) {
        if this.mode = "settings" && saveSettings
            this.RememberSettingsPos(true)
        this.mode := "compact"
        this.docked := false
        AppConfig.UiMode := "compact"
        AppConfig.UiDocked := false
        AppConfig.UiSidebar := true
        sw := A_ScreenWidth, sh := A_ScreenHeight
        w := AppConfig.CompactFixedW, h := AppConfig.CompactFixedH
        x := (this.compactX >= 0) ? this.compactX : (sw - w - 16)
        y := (this.compactY >= 0) ? this.compactY : Integer(sh * 0.2)
        y := Max(0, Min(y, sh - h))
        this.compactW := w, this.compactH := h, this.compactX := x, this.compactY := y
        this.gui.Show("x" x " y" y " w" w " h" h)
        this.ApplyCompactSize()
        this.FillWebView()
        this.PostJson({ cmd: "layout", mode: "compact" })
        AppConfig.UiCompactX := x, AppConfig.UiCompactY := y
        AppConfig.UiCompactW := w, AppConfig.UiCompactH := h
        AppConfig.Save()
    }

    EnterSettings(saveCompact := true) {
        if this.mode = "compact" && saveCompact
            this.RememberCompactPos(true)
        this.mode := "settings"
        this.docked := false
        AppConfig.UiMode := "settings"
        AppConfig.UiDocked := false
        AppConfig.UiSidebar := false
        sw := A_ScreenWidth, sh := A_ScreenHeight
        w := AppConfig.ClampSize(this.fullW, 400, 900, 420)
        h := AppConfig.ClampSize(this.fullH, 400, 1000, 640)
        x := (this.fullX >= 0) ? this.fullX : Integer((sw - w) / 2)
        y := (this.fullY >= 0) ? this.fullY : Integer((sh - h) / 5)
        this.fullW := w, this.fullH := h, this.fullX := x, this.fullY := y
        this.gui.Show("x" x " y" y " w" w " h" h)
        this.FillWebView()
        this.PostJson({ cmd: "layout", mode: "settings" })
        if AppConfig.UiLastTab != ""
            this.PostJson({ cmd: "tab", page: AppConfig.UiLastTab })
        AppConfig.UiSettingsX := x, AppConfig.UiSettingsY := y
        AppConfig.UiSettingsW := w, AppConfig.UiSettingsH := h
        AppConfig.Save()
    }

    EnterDock(savePos := true) {
        if savePos {
            if this.mode = "compact"
                this.RememberCompactPos(true)
            else if this.mode = "settings"
                this.RememberSettingsPos(true)
        }
        this.mode := "docked"
        this.docked := true
        AppConfig.UiMode := "docked"
        AppConfig.SetUiDocked(true)
        sw := A_ScreenWidth, sh := A_ScreenHeight
        pw := 24, ph := 56
        onRight := (this.compactX < 0) || (this.compactX + 40 > sw / 2)
        x := onRight ? (sw - pw - 2) : 2
        y := (AppConfig.UiPeekY >= 0) ? AppConfig.UiPeekY : ((this.compactY >= 0) ? this.compactY : Integer(sh * 0.35))
        y := Max(0, Min(y, sh - ph))
        AppConfig.UiPeekY := y
        this.gui.Show("x" x " y" y " w" pw " h" ph)
        this.FillWebView()
        this.PostJson({ cmd: "layout", mode: "docked" })
        AppConfig.Save()
    }

    ExitDock() {
        sw := A_ScreenWidth, sh := A_ScreenHeight
        WinGetPos(&px, &py, &pw, &ph, this.gui.Hwnd)
        onRight := (px + pw / 2 > sw / 2)
        w := AppConfig.CompactFixedW, h := AppConfig.CompactFixedH
        this.compactW := w, this.compactH := h
        this.compactX := onRight ? (sw - w - 2) : 2
        this.compactY := Max(0, Min(py, sh - h))
        AppConfig.UiPeekY := py
        this.docked := false
        AppConfig.UiDocked := false
        this.EnterCompact(false)
    }

    HideToTray() {
        if this.dragActive
            this.EndDrag()
        if this.resizeActive
            this.EndResize()
        this.gui.Hide()
    }

    ShowFromTray(which := "compact") {
        if which = "settings"
            this.EnterSettings(this.mode = "compact")
        else if which = "dock"
            this.EnterDock()
        else
            this.EnterCompact(this.mode = "settings")
        try WinActivate("ahk_id " this.gui.Hwnd)
    }

    SetupTray() {
        A_IconTip := "AutoPetit"
        try A_TrayMenu.Delete()
        A_TrayMenu.Add("打开小窗", (*) => this.ShowFromTray("compact"))
        A_TrayMenu.Add("打开设置", (*) => this.ShowFromTray("settings"))
        A_TrayMenu.Add("收纳", (*) => this.EnterDock())
        A_TrayMenu.Add()
        A_TrayMenu.Add("总开关", (*) => this.ToggleMaster())
        A_TrayMenu.Add()
        A_TrayMenu.Add("退出", (*) => this.Exit())
        A_TrayMenu.Default := "打开小窗"
        try A_TrayMenu.ClickCount := 1
        this.RefreshTray()
        OnMessage(0x404, this.OnTrayMessage.Bind(this))
    }

    OnTrayMessage(wParam, lParam, *) {
        if lParam = 0x202 || lParam = 0x203
            this.ShowFromTray("compact")
    }

    RefreshTray() {
        try {
            if AppConfig.MasterEnabled
                A_TrayMenu.Check("总开关")
            else
                A_TrayMenu.Uncheck("总开关")
        }
    }

    PushConfig() {
        this.PostJson({ cmd: "config", v: AppConfig.ToUiConfig() })
    }

    PushFields(*) {
        if !this.uiReady
            return
        this.PostJson({
            cmd: "fields",
            f: {
                status: { text: this.lastStatus },
                action: { text: this.lastAction },
                title: { text: this.lastTitle },
                process: { text: this.lastProcess },
                size: { text: this.lastSize },
                bug: this.lastBug,
                fish: this.lastFish,
                tide: this.lastTide,
                hunger: this.lastHunger,
                pickup: this.lastPickup
            }
        })
    }

    CanAct() {
        if !AppConfig.MasterEnabled {
            this.lastAction := "总开关已关闭，已暂停按键"
            return false
        }
        if !this.GameFocused() {
            this.MarkFocusPaused()
            return false
        }
        return true
    }

    GameFocused() {
        return GameWindow.IsFocused()
    }
    MarkFocusPaused() {
        this.lastAction := "未聚焦游戏，已暂停按键"
    }
    ReleaseLMB() {
        if this.lmbDown {
            try Click "Up"
            this.lmbDown := false
        } else {
            try Click "Up"
        }
    }
    PressF() {
        if this.fDown
            return
        Send "{f down}"
        this.fDown := true
    }
    ReleaseF() {
        if this.fDown {
            Send "{f up}"
            this.fDown := false
        } else {
            try Send "{f up}"
        }
    }

    UpdateOverlay() {
        if !AppConfig.ShowOverlay || !this.lastInfo || !this.lastInfo.found
            this.iconBox.Hide()
        else {
            rect := IconSearch.GetSearchRect(this.lastInfo)
            this.iconBox.Show(rect.x, rect.y, rect.w, rect.h)
        }
        this.UpdateEatOverlay()
    }
    UpdateEatOverlay() {
        if !AppConfig.ShowEatOverlay || !this.lastInfo || !this.lastInfo.found {
            this.eatBox.Hide()
            return
        }
        AppConfig.NormalizeEatRect(this.lastInfo.clientW, this.lastInfo.clientH)
        AppConfig.Apply()
        rect := HungerSearch.GetSearchRect(this.lastInfo)
        this.eatBox.Show(rect.x, rect.y, rect.w, rect.h)
    }

    PctOf(v) {
        return Integer(Round((IsNumber(v) ? v : 0) * 100))
    }

    DetectPack(prefix, result, minRatio, goldSkip := false) {
        pct := this.PctOf(result.HasProp("ratio") ? result.ratio : 0)
        thr := this.PctOf(minRatio)
        bar := pct "%/" thr "%"
        if goldSkip
            return { text: bar "  无金色特征", tone: "mute", pct: 0 }
        if result.HasProp("error") && result.error = "missing"
            return { text: bar "  模板缺失", tone: "warn", pct: pct }
        if result.HasProp("error") && result.error != ""
            return { text: bar "  出错", tone: "warn", pct: pct }
        if result.found
            return { text: bar "  已发现", tone: "good", pct: Max(pct, thr) }
        return { text: bar "  未发现", tone: "mute", pct: pct }
    }

    Refresh(*) {
        if this.busy
            return
        this.busy := true
        try this.RefreshInner()
        finally this.busy := false
    }

    RefreshInner() {
        info := GameWindow.GetInfo()
        if info.found {
            this.lastStatus := "已找到游戏窗口  间隔 " AppConfig.ScanIntervalMs "ms" (AppConfig.MasterEnabled ? "" : "  · 总开关关")
            this.lastTitle := info.title
            this.lastProcess := info.process " / " info.class
            this.lastInfo := info
            AppConfig.NormalizeEatRect(info.clientW, info.clientH)
            AppConfig.Apply()
            scan := IconSearch.Scan(info)
            this.UpdateOverlay()
            goldNote := scan.HasProp("goldSkip") && scan.goldSkip ? "  金色预筛：跳过" : (scan.HasProp("gold") && scan.gold ? "  金色预筛：有" : "")
            region := "识别区域 —"
            if scan.rect
                region := "识别 " scan.rect.w "x" scan.rect.h "  Y偏 " AppConfig.RegionOffsetY "  /  " scan.ms "ms" goldNote
            this.lastSize := info.w "x" info.h " / 客户区 " info.clientW "x" info.clientH " / " region
            skip := scan.HasProp("goldSkip") && scan.goldSkip
            this.lastBug := this.DetectPack("捕虫", scan.bug, AppConfig.BugMinRatio, skip)
            this.lastFish := this.DetectPack("钓鱼", scan.fish, AppConfig.FishMinRatio, skip)
            this.lastTide := this.DetectPack("赶海", scan.tide, AppConfig.TideMinRatio, skip)
            if !skip
                this.MaybeAct(scan)
            this.ScanPickup(info)
        } else {
            this.lastStatus := "未找到游戏窗口"
            this.lastTitle := "—"
            this.lastProcess := "PetitPlanet.exe（未运行）"
            this.lastSize := "—"
            this.lastBug := { text: "—", tone: "mute", pct: 0 }
            this.lastFish := { text: "—", tone: "mute", pct: 0 }
            this.lastTide := { text: "—", tone: "mute", pct: 0 }
            this.lastHunger := { text: "—", tone: "mute", pct: 0 }
            this.lastPickup := { text: "—", tone: "mute", pct: 0 }
            this.lastAction := "待命（无游戏窗口）"
            this.lastInfo := 0
            this.seenBug := false
            this.seenFish := false
            this.seenTide := false
            this.pickupVisible := false
            this.ReleaseF()
            this.ReleaseLMB()
            this.fPhase := "idle"
            this.fSource := ""
            this.iconBox.Hide()
            this.eatBox.Hide()
        }
    }

    TickF(*) {
        want := false
        source := ""
        pressMs := AppConfig.PickupPressMs()
        if AppConfig.MasterEnabled && AppConfig.PickupEnabled && this.lastInfo && this.lastInfo.found {
            if AppConfig.PickupTrigger = "always" {
                want := true
                source := "pickup"
                pressMs := AppConfig.PickupPressMs()
            } else if this.pickupVisible {
                want := true
                source := "pickup"
                pressMs := AppConfig.PickupPressMs()
            }
        }
        if !want {
            if this.fDown || this.fPhase != "idle" {
                this.ReleaseF()
                this.fPhase := "idle"
                this.fSource := ""
            }
            return
        }
        if !this.GameFocused() {
            if this.fDown || this.fPhase != "idle" {
                this.ReleaseF()
                this.fPhase := "idle"
                this.fSource := ""
                this.MarkFocusPaused()
            }
            return
        }
        if this.fSource != "" && this.fSource != source {
            this.ReleaseF()
            this.fPhase := "idle"
        }
        this.fSource := source
        gapMs := AppConfig.FReleaseMs
        now := A_TickCount
        if this.fPhase = "idle" {
            this.PressF()
            this.fPhase := "down"
            this.fPhaseStart := now
            this.lastAction := (AppConfig.PickupTrigger = "always") ? "拾取：自动连按 F" : "拾取：识别按 F"
            return
        }
        if this.fPhase = "down" {
            if !this.GameFocused() || (source = "pickup" && !this.pickupVisible) || !AppConfig.MasterEnabled {
                this.ReleaseF()
                this.fPhase := "idle"
                this.fSource := ""
                if !AppConfig.MasterEnabled
                    this.lastAction := "总开关已关闭，已暂停按键"
                else if !this.GameFocused()
                    this.MarkFocusPaused()
                return
            }
            if now - this.fPhaseStart >= pressMs {
                this.ReleaseF()
                this.fPhase := "gap"
                this.fPhaseStart := now
            }
            return
        }
        if this.fPhase = "gap" {
            if now - this.fPhaseStart >= gapMs
                this.fPhase := "idle"
        }
    }

    TickEat(*) {
        if !AppConfig.AutoEat
            return
        info := this.lastInfo
        if !info || !info.found {
            this.lastHunger := { text: "—", tone: "mute", pct: 0 }
            return
        }
        scan := HungerSearch.Scan(info)
        pct := this.PctOf(scan.HasProp("ratio") ? scan.ratio : 0)
        thr := this.PctOf(AppConfig.EatMinRatio)
        if scan.HasProp("error") && scan.error != "" && !scan.found {
            this.lastHunger := { text: pct "%/" thr "%  出错", tone: "warn", pct: pct }
            return
        }
        if scan.found {
            this.lastHunger := { text: pct "%/" thr "%  已发现", tone: "good", pct: Max(pct, thr) }
            if this.CanAct()
                this.DoZPress(pct)
        } else {
            this.lastHunger := { text: pct "%/" thr "%  未发现", tone: "mute", pct: pct }
        }
    }

    MaybeAct(scan) {
        bugOk := this.IsAccepted(scan.bug)
        fishOk := this.IsAccepted(scan.fish)
        tideOk := this.IsAccepted(scan.tide)
        newBug := bugOk && !this.seenBug
        newFish := fishOk && !this.seenFish
        newTide := tideOk && !this.seenTide
        this.seenBug := bugOk
        this.seenFish := fishOk
        this.seenTide := tideOk
        if A_TickCount - this.lastActionTick < AppConfig.ActionCooldownMs
            return
        if !(newFish && AppConfig.AutoFish) && !(newBug && AppConfig.AutoBug) && !(newTide && AppConfig.AutoTide)
            return
        if !this.CanAct()
            return
        if newFish && AppConfig.AutoFish {
            this.DoFishHold(this.PctOf(scan.fish.HasProp("ratio") ? scan.fish.ratio : 0))
            return
        }
        if newBug && AppConfig.AutoBug {
            this.DoClick("捕虫：单击", this.PctOf(scan.bug.HasProp("ratio") ? scan.bug.ratio : 0))
            return
        }
        if newTide && AppConfig.AutoTide {
            this.DoClick("赶海：单击", this.PctOf(scan.tide.HasProp("ratio") ? scan.tide.ratio : 0))
            return
        }
    }

    ScanPickup(info) {
        if !AppConfig.PickupEnabled || AppConfig.PickupTrigger != "recognize" {
            this.lastPickup := { text: (AppConfig.PickupEnabled ? "自动连按中" : "关闭"), tone: "mute", pct: 0 }
            this.pickupVisible := false
            return
        }
        scan := PickupSearch.Scan(info)
        pct := this.PctOf(scan.HasProp("ratio") ? scan.ratio : 0)
        thr := this.PctOf(AppConfig.PickupMinRatio)
        this.lastPickupPct := pct
        if scan.HasProp("error") && scan.error != "" && !scan.found {
            this.lastPickup := { text: pct "%/" thr "%  出错", tone: "warn", pct: pct }
            this.pickupVisible := false
            return
        }
        found := !!scan.found
        this.pickupVisible := found
        if found {
            note := (AppConfig.PickupPress = "hold") ? "（长按循环）" : "（短按循环）"
            this.lastPickup := { text: pct "%/" thr "%  已发现" note, tone: "good", pct: Max(pct, thr) }
        } else {
            this.lastPickup := { text: pct "%/" thr "%  未发现", tone: "mute", pct: pct }
        }
    }

    IsAccepted(result) {
        if !result || !result.HasProp("found")
            return false
        if result.HasProp("error") && result.error != ""
            return false
        return !!result.found
    }

    DoClick(msg, pct := 0) {
        if !this.CanAct()
            return
        hold := AppConfig.ClickHoldMs
        Click "Down"
        this.lmbDown := true
        Sleep hold
        Click "Up"
        this.lmbDown := false
        this.lastActionTick := A_TickCount
        this.lastAction := msg "（" pct "% / " hold "ms）"
    }

    DoFishHold(pct := 0) {
        if !this.CanAct()
            return
        ms := AppConfig.FishHoldMs
        this.lastAction := "钓鱼：按住（" pct "% / " Format("{:.1f}", ms / 1000) " 秒）"
        Click "Down"
        this.lmbDown := true
        elapsed := 0
        step := 50
        while elapsed < ms {
            Sleep step
            elapsed += step
            if !AppConfig.MasterEnabled || !this.GameFocused() {
                this.ReleaseLMB()
                this.lastActionTick := A_TickCount
                if !AppConfig.MasterEnabled
                    this.lastAction := "总开关已关闭，已暂停按键"
                else
                    this.MarkFocusPaused()
                return
            }
        }
        Click "Up"
        this.lmbDown := false
        this.lastActionTick := A_TickCount
        this.lastAction := "钓鱼：已松开（" pct "%）"
    }

    DoZPress(pct := 0) {
        if !this.CanAct()
            return
        hold := AppConfig.ZHoldMs
        Send "{z down}"
        this.zDown := true
        Sleep hold
        Send "{z up}"
        this.zDown := false
        this.lastAction := "饥饿：按 Z（" pct "% / " hold "ms）"
    }

    Capture() {
        dir := A_ScriptDir "\captures"
        DirCreate(dir)
        path := dir "\capture_" FormatTime(, "yyyyMMdd_HHmmss") ".png"
        this.iconBox.Hide()
        this.eatBox.Hide()
        prevMode := this.mode
        this.gui.Hide()
        Sleep 150
        ok := false
        try ok := GameWindow.CaptureClient(path)
        finally {
            if prevMode = "docked"
                this.EnterDock(false)
            else if prevMode = "settings"
                this.EnterSettings(false)
            else
                this.EnterCompact(false)
            this.FillWebView()
            this.UpdateOverlay()
        }
        if !ok {
            MsgBox("截图失败。请确认游戏窗口可见。", "AutoPetit", "Iconx")
            return
        }
        this.lastPreview := path
        ; virtual host path for image
        rel := "captures/" StrReplace(path, A_ScriptDir "\captures\", "")
        rel := StrReplace(rel, "\", "/")
        this.PostJson({ cmd: "preview", path: "https://app.autopetit/" rel })
        this.Refresh()
    }

    OpenCaptures() {
        dir := A_ScriptDir "\captures"
        DirCreate(dir)
        Run('explorer.exe "' dir '"')
    }


    EmergencyStop(*) {
        this.ReleaseAllInputs()
        TrayTip("AutoPetit", "已紧急停止")
        this.Exit()
    }
    ReleaseAllInputs() {
        this.ReleaseF()
        try Send "{z up}"
        this.zDown := false
        this.ReleaseLMB()
    }
    Exit() {
        if this.dragActive
            this.EndDrag()
        if this.resizeActive
            this.EndResize()
        if this.mode = "docked" {
            WinGetPos(, &y, , , this.gui.Hwnd)
            AppConfig.UiPeekY := y
            AppConfig.SetUiDocked(true)
        } else if this.mode = "settings"
            this.RememberSettingsPos(true)
        else
            this.RememberCompactPos(true)
        if this.onScan
            SetTimer(this.onScan, 0)
        if this.onF
            SetTimer(this.onF, 0)
        if this.onEat
            SetTimer(this.onEat, 0)
        if this.onPush
            SetTimer(this.onPush, 0)
        if this.onDrag
            SetTimer(this.onDrag, 0)
        if this.onResize
            SetTimer(this.onResize, 0)
        this.ReleaseAllInputs()
        if this.iconBox
            this.iconBox.Shutdown()
        if this.eatBox
            this.eatBox.Shutdown()
        try this.wvc := 0
        try this.wv := 0
        HungerSearch.Shutdown()
        PickupSearch.Shutdown()
        IconSearch.Shutdown()
        ScreenCapture.Shutdown()
        ExitApp
    }
}

StrJoin(arr, sep := ",") {
    out := ""
    for i, v in arr
        out .= (i = 1 ? "" : sep) v
    return out
}
