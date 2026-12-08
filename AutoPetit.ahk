#Requires AutoHotkey v2.0
; AutoPetit v1.1.1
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
#Include lib\FishRodSearch.ahk
#Include lib\FishingVision.ahk
#Include lib\AppConfig.ahk
#Include lib\RegionOverlay.ahk

app := PreviewApp()
app.Start()
^!q::app.EmergencyStop()
^!s::app.ToggleMaster()

; Alt+1..5：仅游戏窗口前台时切换开关（与紧凑按钮顺序一致）
#HotIf GameWindow.IsFocused()
!1::app.ToggleFeatureByIndex(1)
!2::app.ToggleFeatureByIndex(2)
!3::app.ToggleFeatureByIndex(3)
!4::app.ToggleFeatureByIndex(4)
!5::app.ToggleFeatureByIndex(5)
#HotIf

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
    onRodScan := ""
    onF := ""
    onEat := ""
    onStory := ""
    lastStorySpaceTick := -999999
    onPush := ""
    onDrag := ""
    onResize := ""
    onMouseSafe := ""
    actionArmedAt := 0
    gamePresent := false
    activeScanMs := 0
    activeRodScanMs := 0
    rodFastActive := false
    idleScanMs := 500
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
    rodBox := ""
    rodCircle := ""
    rodEditMode := ""          ; "" | move | resize
    rodEditPrevLmb := false
    rodEditOffX := 0
    rodEditOffY := 0
    rodEditCx := 0
    rodEditCy := 0
    rodEditR := 0
    onRodEdit := ""
    lastStatus := "正在查找…"
    lastAction := "待命"
    lastTitle := "—"
    lastProcess := "—"
    lastSize := "—"
    lastBug := { text: "—", tone: "mute", pct: 0 }
    lastFish := { text: "—", tone: "mute", pct: 0 }
    lastTide := { text: "—", tone: "mute", pct: 0 }
    lastHunger := { text: "—", tone: "mute", pct: 0 }
    lastEatZTick := -999999
    lastPickup := { text: "—", tone: "mute", pct: 0 }
    lastFishRod := { text: "—", tone: "mute", pct: 0 }
    lastFishRodSpot := { text: "—", tone: "mute", pct: 0 }
    lastFishColor := { text: "—", tone: "mute", pct: 0 }
    lastBugTideColor := { text: "—", tone: "mute", pct: 0 }
    lastBugTideMode := { text: "待命", tone: "mute", pct: 0 }
    latchBugTideColor := ""
    seenBugTide := false
    lastFishAll := { text: "—", tone: "mute", pct: 0 }
    fishBusy := false
    lastBitePollTick := 0
    biteConfirmStreak := 0
    fishKeyAbort := false
    fishKeyHook := 0
    bigFishMode := false
    prevPhysLmb := false
    lastUserLmbTick := -999999
    scriptReleaseTick := -999999
    scriptPressTick := -999999
    fishLoopIndex := 0
    fishStartX := 0
    fishStartY := 0
    lastFishMode := { text: "待命", tone: "mute", pct: 0 }
    latchFishA := ""
    latchFishB := ""
    latchFishC := ""
    latchFishD := ""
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
        this.rodBox := DashedOverlay(0x20, 0xC8, 0x40)  ; 绿色鱼竿模板区（备用）
        this.rodCircle := CircleOverlay(0x20, 0xC8, 0x40)  ; 绿色竿点圆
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
        FishLineSearch.Warmup()
        if !FishingVision.Warmup() {
            this.lastAction := "视觉未就绪：" . FishingVision.lastError
            this.lastFish := { text: FishingVision.lastError, tone: "warn", pct: 0 }
        }
        this.onScan := this.Refresh.Bind(this)
        this.onF := this.TickF.Bind(this)
        this.onEat := this.TickEat.Bind(this)
        this.onStory := this.TickStory.Bind(this)
        this.onPush := this.PushFields.Bind(this)
        this.actionArmedAt := A_TickCount + 1500
        this.gamePresent := false
        SetTimer(this.onScan, this.idleScanMs)
        SetTimer(this.onF, 10)
        SetTimer(this.onEat, AppConfig.EatScanMs)
        SetTimer(this.onStory, 200)
        SetTimer(this.onPush, 200)
        this.onMouseSafe := this.TickMouseSafety.Bind(this)
        SetTimer(this.onMouseSafe, 50)
        this.Refresh()
        this.ApplyScanTimer(this.gamePresent)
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
            oldSpotMs := AppConfig.FishRodSpotScanMs
            oldEat := AppConfig.EatScanMs
            AppConfig.SetFromUi(key, val)
            if key = "ScanIntervalMs" && AppConfig.ScanIntervalMs != oldScan && this.onScan
                this.ApplyScanTimer(this.gamePresent)
            if (key = "FishRodSpotScanMs" || key = "FishRodFastScanMs") && AppConfig.FishRodSpotScanMs != oldSpotMs
                this.ApplyRodFastTimer()
            if key = "EatScanMs" && AppConfig.EatScanMs != oldEat && this.onEat
                SetTimer(this.onEat, AppConfig.EatScanMs)
            if key = "MasterEnabled" && !AppConfig.MasterEnabled {
                this.fishKeyAbort := true
                this.ForceReleaseMouse("ui-master-off")
                this.ReleaseF()
                this.fPhase := "idle"
                this.fSource := ""
                this.lastAction := "总开关已关闭，已暂停按键"
            }
            if key = "AutoFish" || key = "MasterEnabled"
                this.ApplyRodFastTimer()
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
                case "resetRodSpot":
                    AppConfig.ResetFishRodSpotCircle(true)
                    this.UpdateRodOverlay()
                    this.PushConfig()
                    this.lastAction := "竿点圆已重置为默认外接圆"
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
        ; 无边框窗：交给系统 HTCAPTION 拖动，避免 ReleaseCapture+轮询在
        ; WebView2 / 脚本 Click Down 后把逻辑左键卡死（表现为全局无法拖窗、
        ; 悬停标题栏按钮被当成按下）。
        if this.resizeActive || this.lmbDown || this.fishBusy
            return
        if !GetKeyState("LButton", "P")
            return
        try DllCall("user32\ReleaseCapture")
        ; WM_NCLBUTTONDOWN=0xA1, HTCAPTION=2
        PostMessage(0xA1, 2, 0, , "ahk_id " this.gui.Hwnd)
        if this.mode = "docked" {
            this.dragActive := true
            if !this.onDrag
                this.onDrag := this.TickDockSnap.Bind(this)
            SetTimer(this.onDrag, 30)
        }
    }

    TickDockSnap(*) {
        if GetKeyState("LButton", "P")
            return
        this.EndDrag()
    }

    TickDrag(*) {
        ; 旧轮询拖动已废弃；保留空实现以防定时器残留
        this.EndDrag()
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
        ; 紧凑窗故意不可缩放；设置窗用自定义边框缩放（Gui 无 +Resize）
        if this.resizeActive || this.dragActive || this.mode = "docked" || this.mode = "compact"
            return
        if this.lmbDown || this.fishBusy
            return
        if !GetKeyState("LButton", "P")
            return
        try DllCall("user32\ReleaseCapture")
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
        ; 脚本按住左键时禁止继续缩放，并结束，避免与钓鱼 Click Down 缠在一起
        if this.lmbDown || this.fishBusy || !GetKeyState("LButton", "P") {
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
        minW := 400, maxW := 900, minH := 400, maxH := 1000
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

    ToggleFeatureByIndex(idx) {
        ; 与紧凑按钮顺序一致：1捕虫赶海 2钓鱼 3吃饭 4拾取 5过剧情
        keys := ["AutoBugTide", "AutoFish", "AutoEat", "PickupEnabled", "AutoSkipStory"]
        if idx < 1 || idx > keys.Length
            return
        key := keys[idx]
        if key = "AutoBugTide" {
            AppConfig.SetAutoBugTide(!AppConfig.AutoBugTide)
            this.lastAction := AppConfig.AutoBugTide ? "已开启：捕虫赶海" : "已关闭：捕虫赶海"
        } else if key = "AutoFish" {
            AppConfig.SetAutoFish(!AppConfig.AutoFish)
            if !AppConfig.AutoFish
                this.fishKeyAbort := true
            this.ApplyRodFastTimer()
            this.lastAction := AppConfig.AutoFish ? "已开启：自动钓鱼" : "已关闭：自动钓鱼"
        } else if key = "AutoEat" {
            AppConfig.SetAutoEat(!AppConfig.AutoEat)
            this.lastAction := AppConfig.AutoEat ? "已开启：自动吃饭" : "已关闭：自动吃饭"
        } else if key = "PickupEnabled" {
            AppConfig.SetPickupEnabled(!AppConfig.PickupEnabled)
            this.lastAction := AppConfig.PickupEnabled ? "已开启：拾取" : "已关闭：拾取"
        } else if key = "AutoSkipStory" {
            AppConfig.SetAutoSkipStory(!AppConfig.AutoSkipStory)
            this.lastAction := AppConfig.AutoSkipStory ? "已开启：过剧情" : "已关闭：过剧情"
        }
        this.PushConfig()
        this.PushFields()
    }

    ToggleMaster(*) {
        AppConfig.SetMasterEnabled(!AppConfig.MasterEnabled)
        if !AppConfig.MasterEnabled {
            this.fishKeyAbort := true
            this.ForceReleaseMouse("hotkey-master-off")
            this.ReleaseF()
            this.fPhase := "idle"
            this.fSource := ""
            this.lastAction := "总开关已关闭，已暂停按键"
        } else
            this.lastAction := "总开关已开启"
        this.ApplyRodFastTimer()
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
                fishRodSpot: { text: "—", tone: "mute", pct: 0 },
                fishColor: { text: "—", tone: "mute", pct: 0 },
                bugTideMode: this.lastBugTideMode,
                fishMode: this.lastFishMode,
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

    ; 有效游戏窗：进程在、客户区尺寸合理（拒绝对空/幽灵 HWND 截图与按键）
    IsLiveGameInfo(info) {
        if !info || !info.HasProp("found") || !info.found || !info.hwnd
            return false
        if !WinExist("ahk_id " info.hwnd)
            return false
        if info.clientW < 640 || info.clientH < 360
            return false
        return true
    }

    ApplyScanTimer(gameOn) {
        if !this.onScan
            return
        ms := gameOn ? AppConfig.ScanIntervalMs : this.idleScanMs
        if ms = this.activeScanMs
            return
        this.activeScanMs := ms
        SetTimer(this.onScan, ms)
    }

    ; 认竿后仅加速右下角竿区；主扫描间隔不变
    ApplyRodFastTimer() {
        ; 竿点快扫已移除（咬钩改 OpenCV）
        if this.onRodScan && this.rodFastActive {
            SetTimer(this.onRodScan, 0)
            this.rodFastActive := false
            this.activeRodScanMs := 0
        }
    }


    TickRodFast(*) {
        ; no-op（保留符号以免旧定时器残留）
    }


    MarkFocusPaused() {
        this.lastAction := "未聚焦游戏，已暂停按键"
    }

    TickMouseSafety(*) {
        ; 只在脚本确实按住过鼠标时干预。禁止对「孤儿逻辑键」无脑 EmitLButtonUp：
        ; 无游戏时旧逻辑会 20ms 刷 Click Up，把用户拖窗/点击打断，表现为全局劫持。
        if !this.lmbDown && !this.fishBusy
            return
        if !AppConfig.MasterEnabled {
            this.ForceReleaseMouse("safe-master-off")
            return
        }
        if !this.GameFocused() {
            this.fishKeyAbort := true
            this.ForceReleaseMouse("safe-unfocused")
            return
        }
        if this.lmbDown && !this.fishBusy && (A_TickCount - this.scriptPressTick) > 800
            this.ForceReleaseMouse("safe-stale-click")
    }

    EmitLButtonUp() {
        try Click "Up"
        try Send "{LButton up}"
        ; MOUSEEVENTF_LEFTUP — 确保系统逻辑左键抬起（Click 偶发不够时）
        DllCall("user32\mouse_event", "UInt", 0x0004, "UInt", 0, "UInt", 0, "UInt", 0, "UPtr", 0)
    }

    ForceReleaseMouse(reason := "") {
        this.fishKeyAbort := true
        if this.fishKeyHook {
            try this.fishKeyHook.Stop()
            this.fishKeyHook := 0
        }
        this.lmbDown := false
        loop 3
            this.EmitLButtonUp()
        this.scriptReleaseTick := A_TickCount
        if this.dragActive
            this.EndDrag()
        if this.resizeActive
            this.EndResize()
        if reason != ""
            this.lastAction := "已强制松开鼠标"
    }

    ReleaseLMB() {
        was := this.lmbDown
        this.lmbDown := false
        this.EmitLButtonUp()
        if was
            this.scriptReleaseTick := A_TickCount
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
            ; 金色框 = 加高内容识别区（钓/虫/海共用 GetFishSearchRect）
            rect := IconSearch.GetFishSearchRect(this.lastInfo)
            this.iconBox.Show(rect.x, rect.y, rect.w, rect.h)
        }
        this.UpdateEatOverlay()
        this.UpdateRodOverlay()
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
    UpdateRodOverlay() {
        if this.rodBox
            this.rodBox.Hide()
        if this.rodCircle
            this.rodCircle.Hide()
    }


    ; 调试：显示竿点圆时，拖圆心移动 / 拖圆周改半径（不点穿，按屏幕距离判定）
    TickRodCircleEdit(*) {
        ; 竿点圆调试已移除
    }


    BuildEditPreviewPts(cx, cy, r) {
        return []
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
        live := this.IsLiveGameInfo(info)
        if live != this.gamePresent {
            this.gamePresent := live
            this.ApplyScanTimer(live)
            if !live {
                this.fishKeyAbort := true
                if this.lmbDown || this.fishBusy
                    this.ForceReleaseMouse("game-lost")
                else {
                    this.ReleaseF()
                    this.fPhase := "idle"
                    this.fSource := ""
                }
            }
        }
        if live {
            this.lastTitle := info.title
            this.lastProcess := info.process " / " info.class
            this.lastInfo := info
            AppConfig.NormalizeEatRect(info.clientW, info.clientH)
            AppConfig.Apply()
            scan := IconSearch.Scan(info)
            this.UpdateOverlay()
            region := "识别区域 —"
            if scan.rect
                region := "识别 " scan.rect.w "x" scan.rect.h "  Y偏 " AppConfig.RegionOffsetY
            this.lastSize := info.w "x" info.h " / 客户区 " info.clientW "x" info.clientH " / " region
            this.UpdateUserLmbGuard()

            bite := { hit: false, note: "关闭", pct: 0 }
            catchHit := { hit: false, bug: false, tongs: false, note: "关闭", pct: 0, bugScore: 0, tongsScore: 0 }
            needVision := FishingVision.ready && ((AppConfig.AutoFish && !this.fishBusy) || AppConfig.AutoBugTide)
            if !FishingVision.ready {
                bite := { hit: false, note: FishingVision.lastError, pct: 0 }
                catchHit := { hit: false, bug: false, tongs: false, note: FishingVision.lastError, pct: 0, bugScore: 0, tongsScore: 0 }
            } else if this.fishBusy {
                bite := { hit: false, note: "拉线中", pct: 50 }
                catchHit := { hit: false, bug: false, tongs: false, note: (AppConfig.AutoBugTide ? FishingVision.lastCatchNote : "关闭"), pct: FishingVision.lastCatchPct, bugScore: 0, tongsScore: 0 }
            } else if needVision {
                ; 单帧合扫；轮询间隔取 BitePollMs 与 ScanIntervalMs 较大者（对齐 ~60ms 专环）
                pollMs := Max(Integer(FishingVision.BitePollMs), Integer(AppConfig.ScanIntervalMs))
                if (A_TickCount - this.lastBitePollTick) >= pollMs {
                    this.lastBitePollTick := A_TickCount
                    wantFish := !!AppConfig.AutoFish
                    wantCatch := !!AppConfig.AutoBugTide
                    pack := FishingVision.DetectScan(info, wantFish, wantCatch)
                    if wantFish
                        bite := pack.bite
                    if wantCatch
                        catchHit := pack.catch
                } else {
                    if AppConfig.AutoFish
                        bite := { hit: false, note: FishingVision.lastBiteNote, pct: FishingVision.lastBitePct }
                    if AppConfig.AutoBugTide
                        catchHit := { hit: false, bug: false, tongs: false, note: FishingVision.lastCatchNote, pct: FishingVision.lastCatchPct, bugScore: 0, tongsScore: 0 }
                }
            }

            this.lastFish := {
                text: bite.note,
                tone: (bite.hit ? "good" : (FishingVision.ready ? "mute" : "warn")),
                pct: bite.HasProp("pct") ? bite.pct : 0
            }
            this.lastFishRod := { text: "—", tone: "mute", pct: 0 }
            this.lastFishRodSpot := { text: "已停用", tone: "mute", pct: 0 }
            this.lastFishColor := { text: "已停用", tone: "mute", pct: 0 }

            bugScore := catchHit.HasProp("bugScore") ? catchHit.bugScore : 0
            tongsScore := catchHit.HasProp("tongsScore") ? catchHit.tongsScore : 0
            this.lastBug := {
                text: (catchHit.HasProp("bug") && catchHit.bug)
                    ? Format("命中 {1:.2f}", bugScore)
                    : (AppConfig.AutoBugTide ? Format("监视 {1:.2f}", bugScore) : "关闭"),
                tone: (catchHit.HasProp("bug") && catchHit.bug) ? "good" : "mute",
                pct: Integer(Round(Min(100, bugScore * 100)))
            }
            this.lastTide := {
                text: (catchHit.HasProp("tongs") && catchHit.tongs)
                    ? Format("命中 {1:.2f}", tongsScore)
                    : (AppConfig.AutoBugTide ? Format("监视 {1:.2f}", tongsScore) : "关闭"),
                tone: (catchHit.HasProp("tongs") && catchHit.tongs) ? "good" : "mute",
                pct: Integer(Round(Min(100, tongsScore * 100)))
            }
            this.lastBugTideColor := { text: "已停用", tone: "mute", pct: 0 }
            if AppConfig.AutoBugTide {
                if catchHit.HasProp("hit") && catchHit.hit
                    this.lastBugTideMode := { text: "OpenCV 命中", tone: "good", pct: catchHit.pct }
                else
                    this.lastBugTideMode := { text: "监视中", tone: "mute", pct: 20 }
            } else
                this.lastBugTideMode := { text: "关闭", tone: "mute", pct: 0 }

            this.RefreshFishCueLatch(bite)
            if !this.fishBusy
                this.MaybeAct(scan, bite, catchHit)
            this.ApplyScanTimer(true)
            this.lastStatus := "已找到游戏窗口  间隔 " AppConfig.ScanIntervalMs "ms · OpenCV" (AppConfig.MasterEnabled ? "" : "  · 总开关关")
            this.ScanPickup(info)
        } else {
            this.lastStatus := "未找到游戏窗口"
            this.lastTitle := "—"
            this.lastProcess := "PetitPlanet.exe（未运行）"
            this.lastSize := "—"
            this.lastBug := { text: "—", tone: "mute", pct: 0 }
            this.lastFish := { text: "—", tone: "mute", pct: 0 }
            this.lastFishRod := { text: "—", tone: "mute", pct: 0 }
            this.lastFishRodSpot := { text: "—", tone: "mute", pct: 0 }
            this.lastFishColor := { text: "—", tone: "mute", pct: 0 }
            this.lastBugTideColor := { text: "—", tone: "mute", pct: 0 }
            this.lastBugTideMode := { text: "待命", tone: "mute", pct: 0 }
            this.latchBugTideColor := ""
            this.lastFishMode := { text: "待命", tone: "mute", pct: 0 }
            this.lastFishAll := { text: "—", tone: "mute", pct: 0 }
            this.latchFishA := ""
            this.latchFishB := ""
            this.latchFishC := ""
            this.latchFishD := ""
            this.lastTide := { text: "—", tone: "mute", pct: 0 }
            this.lastHunger := { text: "—", tone: "mute", pct: 0 }
            this.lastPickup := { text: "—", tone: "mute", pct: 0 }
            this.lastAction := "待命（无游戏窗口）"
            this.lastInfo := 0
            this.seenBug := false
            this.seenFish := false
            this.seenTide := false
            this.seenBugTide := false
            this.biteConfirmStreak := 0
            this.pickupVisible := false
            this.iconBox.Hide()
            this.eatBox.Hide()
            this.rodBox.Hide()
            if this.rodCircle
                this.rodCircle.Hide()
        }
    }


    ; 拾取循环是否进行中（prehold/down/gap）：此期间不重新识别，避免长按/空档被打断
    PickupCycleActive() {
        return this.fSource = "pickup" && this.fPhase != "" && this.fPhase != "idle"
    }

    TickF(*) {
        want := false
        source := ""
        pressMs := AppConfig.PickupPressMs()
        inCycle := this.PickupCycleActive()
        if AppConfig.MasterEnabled && AppConfig.PickupEnabled && this.lastInfo && this.lastInfo.found {
            if AppConfig.PickupTrigger = "always" {
                want := true
                source := "pickup"
                pressMs := AppConfig.PickupPressMs()
            } else if this.pickupVisible || inCycle {
                ; 识别模式：已开环则跑完「长按→空档」再回头识别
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
            ; 识别模式仅在 idle 且可见时起步；always 模式每轮 idle 即起步
            if AppConfig.PickupTrigger = "recognize" && !this.pickupVisible
                return
            if AppConfig.PickupPress = "hold" && AppConfig.PickupPreHoldMs > 0 {
                this.fPhase := "prehold"
                this.fPhaseStart := now
                this.lastAction := (AppConfig.PickupTrigger = "always") ? "拾取：长按前等待" : "拾取：识别后等待长按"
                return
            }
            this.PressF()
            this.fPhase := "down"
            this.fPhaseStart := now
            this.lastAction := (AppConfig.PickupPress = "hold")
                ? ((AppConfig.PickupTrigger = "always") ? "拾取：自动长按 F" : "拾取：识别长按 F")
                : ((AppConfig.PickupTrigger = "always") ? "拾取：自动连按 F" : "拾取：识别按 F")
            return
        }
        if this.fPhase = "prehold" {
            if !this.GameFocused() || !AppConfig.MasterEnabled {
                this.fPhase := "idle"
                this.fSource := ""
                if !AppConfig.MasterEnabled
                    this.lastAction := "总开关已关闭，已暂停按键"
                else
                    this.MarkFocusPaused()
                return
            }
            ; 识别模式：prehold 已开环，不再因图标闪断而取消
            if now - this.fPhaseStart >= AppConfig.PickupPreHoldMs {
                this.PressF()
                this.fPhase := "down"
                this.fPhaseStart := now
                this.lastAction := (AppConfig.PickupTrigger = "always") ? "拾取：自动长按 F" : "拾取：识别长按 F"
            }
            return
        }
        if this.fPhase = "down" {
            if !this.GameFocused() || !AppConfig.MasterEnabled {
                this.ReleaseF()
                this.fPhase := "idle"
                this.fSource := ""
                if !AppConfig.MasterEnabled
                    this.lastAction := "总开关已关闭，已暂停按键"
                else
                    this.MarkFocusPaused()
                return
            }
            ; 长按/短按期间不因拾取图标消失而中断
            if now - this.fPhaseStart >= pressMs {
                this.ReleaseF()
                this.fPhase := "gap"
                this.fPhaseStart := now
                this.lastAction := Format("拾取：空档 {1}ms（暂停识别）", gapMs)
            }
            return
        }
        if this.fPhase = "gap" {
            if !AppConfig.MasterEnabled {
                this.fPhase := "idle"
                this.fSource := ""
                this.lastAction := "总开关已关闭，已暂停按键"
                return
            }
            if now - this.fPhaseStart >= gapMs {
                this.fPhase := "idle"
                this.fSource := ""
                this.lastAction := "拾取：空档结束，恢复识别"
            }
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
            cool := Max(500, Integer(AppConfig.EatZCooldownMs))
            if this.CanAct() && (A_TickCount - this.lastEatZTick) >= cool {
                this.DoZPress(pct)
                this.lastEatZTick := A_TickCount
            }
        } else {
            this.lastHunger := { text: pct "%/" thr "%  未发现", tone: "mute", pct: pct }
        }
    }

    RodPack(rod) {
        return FishingVision.StatusPack()
    }


    SpotPack(spot) {
        return { text: "已停用", tone: "mute", pct: 0 }
    }


    RefreshFishCueLatch(bite) {
        if bite && bite.HasProp("hit") && bite.hit {
            detail := bite.HasProp("note") ? bite.note : "咬钩"
            this.latchFishA := "已触发 " . detail
            this.lastFish.text := this.latchFishA
            this.lastFish.tone := "good"
            this.lastFish.pct := 100
            this.lastFishMode := { text: "咬钩触发", tone: "good", pct: 100 }
        } else if this.latchFishA != "" && this.fishBusy {
            this.lastFish.text := this.latchFishA
            this.lastFish.tone := "good"
            this.lastFish.pct := 100
        } else {
            this.latchFishA := ""
            this.lastFishMode := { text: (AppConfig.AutoFish ? "监视咬钩" : "关闭"), tone: "mute", pct: 0 }
        }
        this.latchFishB := ""
        this.latchFishC := ""
        this.latchFishD := ""
        this.lastFishAll := this.lastFish
    }


    UpdateUserLmbGuard() {

        phys := GetKeyState("LButton", "P")
        ; 仅真实用户松开物理左键时开保护；脚本 Click Up 不计
        if this.prevPhysLmb && !phys {
            ours := this.lmbDown || this.fishBusy || this.bigFishMode
                || (A_TickCount - this.scriptReleaseTick) < 200
            if !ours
                this.lastUserLmbTick := A_TickCount
        }
        this.prevPhysLmb := phys
    }

    UserClickGuarded() {
        guard := Max(0, Integer(AppConfig.FishUserClickGuardMs))
        if guard <= 0
            return false
        return (A_TickCount - this.lastUserLmbTick) < guard
    }

    MaybeAct(scan, bite := 0, catchHit := 0) {
        if this.fishBusy
            return
        if A_TickCount < this.actionArmedAt
            return
        if this.dragActive || this.resizeActive
            return
        if !this.gamePresent
            return
        bugOk := catchHit && catchHit.HasProp("bug") && catchHit.bug
        tideOk := catchHit && catchHit.HasProp("tongs") && catchHit.tongs
        fishHit := bite && bite.HasProp("hit") && bite.hit
        guarded := this.UserClickGuarded()
        if guarded
            fishHit := false
        ; 咬钩双帧确认，漏一帧清零（降低闪帧误触发）
        if AppConfig.AutoFish && fishHit
            this.biteConfirmStreak += 1
        else
            this.biteConfirmStreak := 0
        fishOk := this.biteConfirmStreak >= 2
        btHit := bugOk || tideOk
        newBugTide := btHit && !this.seenBugTide
        newFish := fishOk && !this.seenFish
        this.seenBug := bugOk
        this.seenTide := tideOk
        this.seenBugTide := btHit
        this.seenFish := fishOk
        if A_TickCount - this.lastActionTick < AppConfig.ActionCooldownMs
            return
        if !(newFish && AppConfig.AutoFish) && !(newBugTide && AppConfig.AutoBugTide)
            return
        if !this.CanAct()
            return
        if newFish && AppConfig.AutoFish {
            pct := bite.HasProp("pct") ? bite.pct : 80
            this.biteConfirmStreak := 0
            this.DoFishCycle(pct, "咬钩图标")
            return
        }
        if newBugTide && AppConfig.AutoBugTide {
            if bugOk {
                pct := Integer(Round(Min(100, (catchHit.HasProp("bugScore") ? catchHit.bugScore : 0) * 100)))
                this.DoClick("捕虫：单击", pct)
            } else {
                pct := Integer(Round(Min(100, (catchHit.HasProp("tongsScore") ? catchHit.tongsScore : 0) * 100)))
                this.DoClick("赶海：单击", pct)
            }
        }
    }


    ScanPickup(info) {
        if !AppConfig.PickupEnabled || AppConfig.PickupTrigger != "recognize" {
            this.lastPickup := { text: (AppConfig.PickupEnabled ? "自动连按中" : "关闭"), tone: "mute", pct: 0 }
            this.pickupVisible := false
            return
        }
        thr := this.PctOf(AppConfig.PickupMinRatio)
        ; 循环中（长按前等待 / 按下 / 空档）不扫拾取，保留上次分数供调试显示
        if this.PickupCycleActive() {
            pct := this.lastPickupPct
            phaseNote := "循环中"
            if this.fPhase = "prehold"
                phaseNote := "长按前等待"
            else if this.fPhase = "down"
                phaseNote := (AppConfig.PickupPress = "hold") ? "长按中" : "短按中"
            else if this.fPhase = "gap"
                phaseNote := "空档中"
            this.lastPickup := { text: pct "%/" thr "%  " phaseNote "（暂停识别）", tone: "good", pct: Max(pct, thr) }
            return
        }
        scan := PickupSearch.Scan(info)
        pct := this.PctOf(scan.HasProp("ratio") ? scan.ratio : 0)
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
        if this.lmbDown || this.fishBusy
            return
        hold := AppConfig.ClickHoldMs
        this.lmbDown := true
        this.scriptPressTick := A_TickCount
        try {
            Click "Down"
            Sleep hold
        } finally {
            this.EmitLButtonUp()
            this.lmbDown := false
            this.scriptReleaseTick := A_TickCount
        }
        this.lastActionTick := A_TickCount
        this.lastAction := msg "（" pct "% / " hold "ms）"
    }
    PressLMB() {
        if this.lmbDown
            return
        if !AppConfig.MasterEnabled || !this.GameFocused()
            return
        Click "Down"
        this.lmbDown := true
        this.scriptPressTick := A_TickCount
    }

    PlayerInterrupted() {
        if this.fishKeyAbort
            return true
        thresh := Max(2, Integer(AppConfig.FishAbortMovePx))
        MouseGetPos(&mx, &my)
        if Abs(mx - this.fishStartX) > thresh || Abs(my - this.fishStartY) > thresh
            return true
        phys := GetKeyState("LButton", "P")
        if this.lmbDown {
            if !phys && (A_TickCount - this.scriptPressTick) > 100
                return true
        } else {
            if phys && (A_TickCount - this.scriptReleaseTick) > 100
                return true
        }
        return false
    }

    DoFishCycle(pct := 0, reason := "咬钩图标") {
        if !this.CanAct()
            return
        if this.fishBusy
            return
        this.fishBusy := true
        this.bigFishMode := false
        this.fishKeyAbort := false
        MouseGetPos(&sx, &sy)
        this.fishStartX := sx
        this.fishStartY := sy
        aborted := false
        outcome := "running"
        ih := 0
        scanMs := Max(1, Integer(AppConfig.FishLineScanMs))
        try {
            try {
                ih := InputHook("L0")
                ih.MinSendLevel := 1
                ih.KeyOpt("{All}", "N")
                ih.OnKeyDown := this.OnFishKeyDown.Bind(this)
                ih.Start()
                this.fishKeyHook := ih
            } catch {
                ih := 0
                this.fishKeyHook := 0
            }
            this.lastAction := "钓鱼：" . reason . " 红停白拉"
            this.lastFishMode := { text: "拉线中", tone: "good", pct: 50 }
            this.PressLMB()
            this.ApplyScanTimer(this.gamePresent)

            reelStart := A_TickCount
            tabStreak := 0
            lastHudCheck := 0
            ; 安全上限：HUD 异常时避免死循环（正常靠 idle 结束）
            reelDeadline := reelStart + Integer(FishingVision.ReelTimeoutS * 1000)

            loop {
                if !AppConfig.MasterEnabled || !AppConfig.AutoFish || !this.GameFocused() || this.PlayerInterrupted() {
                    aborted := true
                    outcome := "stopped"
                    break
                }
                now := A_TickCount
                if now >= reelDeadline {
                    outcome := "timeout"
                    break
                }
                info := this.lastInfo
                if !info || !info.found
                    info := GameWindow.GetInfo()

                ; v1.0.3：框内见危险红 → 立刻松并保持松；无红 → 按住
                line := FishLineSearch.Scan(info)
                if line.found && Integer(line.level) >= 3 {
                    this.ReleaseLMB()
                    this.lastFishMode := { text: "拉线（危险·松开）", tone: "warn", pct: 100 }
                    this.lastAction := "钓鱼：见红松开 " . line.note
                } else {
                    this.PressLMB()
                    if line.found {
                        this.lastFishMode := { text: "拉线（" . line.name . "·按住）", tone: "good", pct: line.pct }
                        this.lastAction := "钓鱼：无红按住 " . line.note
                    } else {
                        this.lastFishMode := { text: "拉线（无红·按住）", tone: "good", pct: 30 }
                        this.lastAction := "钓鱼：无红按住"
                    }
                }

                ; 右下角 idle HUD（Tab）连续 2 帧 → 上鱼结束
                if (now - lastHudCheck) >= 60 {
                    lastHudCheck := now
                    idle := false
                    if FishingVision.ready && (now - reelStart) >= 800
                        idle := FishingVision.CheckIdle(info)
                    if idle {
                        tabStreak += 1
                        if tabStreak >= 2 {
                            this.ReleaseLMB()
                            outcome := "caught"
                            break
                        }
                    } else
                        tabStreak := 0
                }

                Sleep scanMs
            }
        } finally {
            this.lmbDown := false
            this.EmitLButtonUp()
            this.scriptReleaseTick := A_TickCount
            if ih {
                try ih.Stop()
            }
            this.fishKeyHook := 0
            this.fishKeyAbort := false
            this.fishBusy := false
            this.fishLoopIndex := 0
            this.lastActionTick := A_TickCount
            this.seenFish := true
            this.biteConfirmStreak := 0
            if !AppConfig.MasterEnabled {
                this.lastAction := "总开关已关闭，已暂停按键"
                this.lastFishMode := { text: "待命", tone: "mute", pct: 0 }
            } else if !this.GameFocused() {
                this.MarkFocusPaused()
                this.lastFishMode := { text: "待命", tone: "mute", pct: 0 }
            } else if aborted {
                this.lastAction := "钓鱼：玩家操作，已中止"
                this.lastFishMode := { text: "待命", tone: "mute", pct: 0 }
            } else {
                this.lastAction := "钓鱼：完成（" . reason . " / " . outcome . "）"
                this.lastFishMode := { text: "待命", tone: "mute", pct: 0 }
            }
        }
    }


    OnFishKeyDown(ih, vk, sc) {
        ; MinSendLevel=1：脚本 Send（level 0）不触发；物理按键会中止
        ; Alt+1..5 为功能开关，不当作钓鱼中止
        if GetKeyState("Alt", "P") {
            v := Integer(vk)
            if (v >= 0x31 && v <= 0x35) || (v >= 0x61 && v <= 0x65)
                return
        }
        this.fishKeyAbort := true
    }


    TickStory(*) {
        if !AppConfig.AutoSkipStory || !AppConfig.MasterEnabled
            return
        if !this.GameFocused()
            return
        if this.fishBusy
            return
        gap := Max(500, Integer(AppConfig.StorySpaceMs))
        if (A_TickCount - this.lastStorySpaceTick) < gap
            return
        Send "{Space}"
        this.lastStorySpaceTick := A_TickCount
        this.lastAction := "过剧情：空格（间隔 " . Format("{:.1f}", gap / 1000) . "s）"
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
        this.rodBox.Hide()
        if this.rodCircle
            this.rodCircle.Hide()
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
        try FishingVision.Shutdown()
        this.ReleaseAllInputs()
        TrayTip("AutoPetit", "已紧急停止")
        this.Exit()
    }
    ReleaseAllInputs() {
        this.fishKeyAbort := true
        this.ReleaseF()
        try Send "{z up}"
        this.zDown := false
        this.ForceReleaseMouse("release-all")
    }
    Exit() {
        try FishingVision.Shutdown()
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
        if this.onScan {
            SetTimer(this.onScan, 0)
            this.activeScanMs := 0
        }
        if this.onRodScan {
            SetTimer(this.onRodScan, 0)
            this.rodFastActive := false
            this.activeRodScanMs := 0
        }
        if this.onF
            SetTimer(this.onF, 0)
        if this.onEat
            SetTimer(this.onEat, 0)
        if this.onStory
            SetTimer(this.onStory, 0)
        if this.onPush
            SetTimer(this.onPush, 0)
        if this.onDrag
            SetTimer(this.onDrag, 0)
        if this.onResize
            SetTimer(this.onResize, 0)
        if this.onMouseSafe
            SetTimer(this.onMouseSafe, 0)
        if this.onRodEdit
            SetTimer(this.onRodEdit, 0)
        if this.onRodScan
            SetTimer(this.onRodScan, 0)
        this.ReleaseAllInputs()
        if this.iconBox
            this.iconBox.Shutdown()
        if this.eatBox
            this.eatBox.Shutdown()
        if this.rodBox
            this.rodBox.Shutdown()
        if this.rodCircle
            this.rodCircle.Shutdown()
        try this.wvc := 0
        try this.wv := 0
        try FishingVision.Shutdown()
        HungerSearch.Shutdown()
        PickupSearch.Shutdown()
        FishLineSearch.Shutdown()
        BugTideColorBlockSearch.Shutdown()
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
