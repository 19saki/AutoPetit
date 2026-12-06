#Requires AutoHotkey v2.0

class AppConfig {
    static Path := A_ScriptDir "\config.ini"
    static RegionRatio := 0.33
    static RegionOffsetY := -70
    static ShowOverlay := true
    static ShowEatOverlay := true
    static ScanIntervalMs := 20
    static AutoBug := true
    static AutoTide := true
    static AutoFish := true
    static FishHoldMs := 3000
    static ClickHoldMs := 50
    static AutoF := false
    static FMode := "click"
    static FClickHoldMs := 50
    static FHoldMs := 1000
    static PickupFHoldMs := 2000
    static FReleaseMs := 50
    static AutoEat := true
    static EatScanMs := 500
    static EatMinRatio := 0.75
    static BugMinRatio := 0.96
    static FishMinRatio := 0.94
    static TideMinRatio := 0.96
    static AutoPickup := false
    static PickupFMode := "click"
    static PickupMinRatio := 0.70
    static ZHoldMs := 50
    static EatX := 610
    static EatY := 238
    static EatW := 694
    static EatH := 72
    static MinRatio := 0.15
    static ActionCooldownMs := 250
    static MasterEnabled := true
    ; Unified pickup
    static PickupEnabled := false
    static PickupTrigger := "recognize"  ; always | recognize
    static PickupPress := "click"        ; click | hold
    ; UI sizes — compact is the default in-game window
    static UiMode := "compact"  ; compact | settings | docked
    static CompactFixedW := 160
    static CompactFixedH := 500
    static UiCompactX := -1
    static UiCompactY := -1
    static UiCompactW := 160
    static UiCompactH := 500
    static UiSettingsX := -1
    static UiSettingsY := -1
    static UiSettingsW := 420
    static UiSettingsH := 640
    static UiDocked := false
    static UiPeekY := -1
    static UiLastTab := "viz"
    ; legacy aliases kept for migration
    static UiSidebar := true
    static UiWinX := -1
    static UiWinY := -1
    static UiWinW := 420
    static UiWinH := 460
    static UiSidebarX := -1
    static UiSidebarY := -1
    static UiSidebarW := 160
    static UiSidebarH := 500

    static Load() {
        if FileExist(this.Path) {
            raw := IniRead(this.Path, "Search", "RegionRatio", "0.33")
            this.RegionRatio := this.Clamp(Number(raw))
            this.RegionOffsetY := Integer(Number(IniRead(this.Path, "Search", "RegionOffsetY", "-70")))
            this.ShowOverlay := (IniRead(this.Path, "Search", "ShowOverlay", "1") = "1")
            this.ShowEatOverlay := (IniRead(this.Path, "Search", "ShowEatOverlay", "1") = "1")
            this.ScanIntervalMs := this.ClampScanMs(Integer(Number(IniRead(this.Path, "Search", "ScanIntervalMs", "20"))))
            this.EatX := Integer(Number(IniRead(this.Path, "Search", "EatX", "610")))
            this.EatY := Integer(Number(IniRead(this.Path, "Search", "EatY", "238")))
            this.EatW := Integer(Number(IniRead(this.Path, "Search", "EatW", "694")))
            this.EatH := Integer(Number(IniRead(this.Path, "Search", "EatH", "72")))
            this.AutoBug := (IniRead(this.Path, "Action", "AutoBug", "1") = "1")
            this.AutoTide := (IniRead(this.Path, "Action", "AutoTide", "1") = "1")
            this.AutoFish := (IniRead(this.Path, "Action", "AutoFish", "1") = "1")
            this.FishHoldMs := Max(100, Integer(Number(IniRead(this.Path, "Action", "FishHoldMs", "3000"))))
            this.ClickHoldMs := Max(1, Integer(Number(IniRead(this.Path, "Action", "ClickHoldMs", "50"))))
            this.AutoF := (IniRead(this.Path, "Action", "AutoF", "0") = "1")
            mode := StrLower(IniRead(this.Path, "Action", "FMode", "click"))
            this.FMode := (mode = "hold") ? "hold" : "click"
            this.FClickHoldMs := Max(1, Integer(Number(IniRead(this.Path, "Action", "FClickHoldMs", "50"))))
            this.FHoldMs := Max(1, Integer(Number(IniRead(this.Path, "Action", "FHoldMs", "1000"))))
            rawPickHold := IniRead(this.Path, "Action", "PickupFHoldMs", "")
            if (rawPickHold = "" || rawPickHold = "ERROR")
                this.PickupFHoldMs := Max(1, this.FHoldMs * 2)
            else
                this.PickupFHoldMs := Max(1, Integer(Number(rawPickHold)))
            this.FReleaseMs := Max(1, Integer(Number(IniRead(this.Path, "Action", "FReleaseMs", "50"))))
            this.AutoEat := (IniRead(this.Path, "Action", "AutoEat", "1") = "1")
            this.EatScanMs := Max(100, Integer(Number(IniRead(this.Path, "Action", "EatScanMs", "500"))))
            this.EatMinRatio := this.ClampEatRatio(Number(IniRead(this.Path, "Action", "EatMinRatio", "0.75")))
            this.BugMinRatio := this.ClampIconRatio(Number(IniRead(this.Path, "Action", "BugMinRatio", "0.96")), 0.96)
            this.FishMinRatio := this.ClampIconRatio(Number(IniRead(this.Path, "Action", "FishMinRatio", "0.94")), 0.94)
            this.TideMinRatio := this.ClampIconRatio(Number(IniRead(this.Path, "Action", "TideMinRatio", "0.96")), 0.96)
            this.AutoPickup := (IniRead(this.Path, "Action", "AutoPickup", "0") = "1")
            pmode := StrLower(IniRead(this.Path, "Action", "PickupFMode", "click"))
            this.PickupFMode := (pmode = "hold") ? "hold" : "click"
            this.PickupMinRatio := this.ClampIconRatio(Number(IniRead(this.Path, "Action", "PickupMinRatio", "0.70")), 0.70)
            this.ZHoldMs := Max(1, Integer(Number(IniRead(this.Path, "Action", "ZHoldMs", "50"))))
            this.MasterEnabled := (IniRead(this.Path, "Action", "MasterEnabled", "1") = "1")
            this.ActionCooldownMs := Max(0, Integer(Number(IniRead(this.Path, "Action", "ActionCooldownMs", "250"))))
            this.MigratePickupUnified()
            this.LoadUiGeometry()
        } else {
            this.RegionRatio := 0.33
            this.RegionOffsetY := -70
            this.ShowOverlay := true
            this.ShowEatOverlay := true
            this.ScanIntervalMs := 20
            this.EatX := 610
            this.EatY := 238
            this.EatW := 694
            this.EatH := 72
            this.AutoBug := true
            this.AutoTide := true
            this.AutoFish := true
            this.FishHoldMs := 3000
            this.ClickHoldMs := 50
            this.AutoF := false
            this.FMode := "click"
            this.FClickHoldMs := 50
            this.FHoldMs := 1000
            this.PickupFHoldMs := 2000
            this.FReleaseMs := 50
            this.AutoEat := true
            this.EatScanMs := 500
            this.EatMinRatio := 0.75
            this.BugMinRatio := 0.96
            this.FishMinRatio := 0.94
            this.TideMinRatio := 0.96
            this.AutoPickup := false
            this.PickupFMode := "click"
            this.PickupMinRatio := 0.70
            this.ZHoldMs := 50
            this.MasterEnabled := true
            this.ActionCooldownMs := 250
            this.PickupEnabled := false
            this.PickupTrigger := "recognize"
            this.PickupPress := "click"
            this.UiMode := "compact"
            this.UiCompactW := 160
            this.UiCompactH := 500
            this.UiSettingsW := 420
            this.UiSettingsH := 640
            this.UiDocked := false
            this.UiPeekY := -1
            this.UiLastTab := "viz"
        }
        this.SyncLegacyPickup()
        this.Apply()
    }

    static MigratePickupUnified() {
        rawEn := IniRead(this.Path, "Action", "PickupEnabled", "")
        rawTr := StrLower(IniRead(this.Path, "Action", "PickupTrigger", ""))
        rawPr := StrLower(IniRead(this.Path, "Action", "PickupPress", ""))
        if (rawEn != "" && rawEn != "ERROR") {
            this.PickupEnabled := (rawEn = "1")
            this.PickupTrigger := (rawTr = "always") ? "always" : "recognize"
            this.PickupPress := (rawPr = "hold") ? "hold" : "click"
            return
        }
        ; migrate from AutoF / AutoPickup
        if this.AutoF {
            this.PickupEnabled := true
            this.PickupTrigger := "always"
            this.PickupPress := this.FMode
        } else if this.AutoPickup {
            this.PickupEnabled := true
            this.PickupTrigger := "recognize"
            this.PickupPress := this.PickupFMode
        } else {
            this.PickupEnabled := false
            this.PickupTrigger := "recognize"
            this.PickupPress := this.PickupFMode
        }
    }

    static SyncLegacyPickup() {
        ; Keep old keys in sync for rollback compatibility
        if this.PickupEnabled {
            if this.PickupTrigger = "always" {
                this.AutoF := true
                this.AutoPickup := false
                this.FMode := this.PickupPress
            } else {
                this.AutoF := false
                this.AutoPickup := true
                this.PickupFMode := this.PickupPress
            }
        } else {
            this.AutoF := false
            this.AutoPickup := false
        }
    }

    static LoadUiGeometry() {
        this.UiDocked := (IniRead(this.Path, "UI", "UiDocked", "0") = "1")
        this.UiPeekY := Integer(Number(IniRead(this.Path, "UI", "UiPeekY", "-1")))
        this.UiLastTab := IniRead(this.Path, "UI", "UiLastTab", "viz")
        mode := StrLower(IniRead(this.Path, "UI", "UiMode", ""))
        if mode = "settings" || mode = "compact" || mode = "docked"
            this.UiMode := mode
        else if this.UiDocked
            this.UiMode := "docked"
        else if IniRead(this.Path, "UI", "UiSidebar", "1") = "0"
            this.UiMode := "settings"
        else
            this.UiMode := "compact"

        this.UiCompactX := Integer(Number(IniRead(this.Path, "UI", "UiCompactX", IniRead(this.Path, "UI", "UiSidebarX", "-1"))))
        this.UiCompactY := Integer(Number(IniRead(this.Path, "UI", "UiCompactY", IniRead(this.Path, "UI", "UiSidebarY", "-1"))))
        this.UiCompactW := this.CompactFixedW
        this.UiCompactH := this.CompactFixedH

        this.UiSettingsX := Integer(Number(IniRead(this.Path, "UI", "UiSettingsX", IniRead(this.Path, "UI", "UiWinX", "-1"))))
        this.UiSettingsY := Integer(Number(IniRead(this.Path, "UI", "UiSettingsY", IniRead(this.Path, "UI", "UiWinY", "-1"))))
        sw := Integer(Number(IniRead(this.Path, "UI", "UiSettingsW", IniRead(this.Path, "UI", "UiWinW", "420"))))
        sh := Integer(Number(IniRead(this.Path, "UI", "UiSettingsH", IniRead(this.Path, "UI", "UiWinH", "640"))))
        this.UiSettingsW := this.ClampSize(sw, 400, 900, 420)
        this.UiSettingsH := this.ClampSize(sh, 400, 1000, 640)

        ; mirror legacy
        this.UiSidebar := (this.UiMode != "settings")
        this.UiWinW := this.UiSettingsW
        this.UiWinH := this.UiSettingsH
        this.UiWinX := this.UiSettingsX
        this.UiWinY := this.UiSettingsY
        this.UiSidebarW := this.UiCompactW
        this.UiSidebarH := this.UiCompactH
        this.UiSidebarX := this.UiCompactX
        this.UiSidebarY := this.UiCompactY
    }

    static ClampSize(v, minV, maxV, fallback) {
        v := Integer(v)
        if v < minV || v > maxV
            return fallback
        return v
    }

    static SetRatio(ratio, save := true) {
        this.RegionRatio := this.Clamp(ratio)
        this.Apply()
        if save
            this.Save()
    }
    static SetShowOverlay(on, save := true) {
        this.ShowOverlay := !!on
        if save
            this.Save()
    }
    static SetShowEatOverlay(on, save := true) {
        this.ShowEatOverlay := !!on
        if save
            this.Save()
    }
    static SetScanIntervalMs(ms, save := true) {
        this.ScanIntervalMs := this.ClampScanMs(ms)
        if save
            this.Save()
    }
    static ClampScanMs(ms) {
        ms := Integer(ms)
        if ms < 10
            return 10
        if ms > 200
            return 200
        return ms
    }
    static SetAutoBug(on, save := true) {
        this.AutoBug := !!on
        if save
            this.Save()
    }
    static SetAutoTide(on, save := true) {
        this.AutoTide := !!on
        if save
            this.Save()
    }
    static SetAutoFish(on, save := true) {
        this.AutoFish := !!on
        if save
            this.Save()
    }
    static SetAutoEat(on, save := true) {
        this.AutoEat := !!on
        if save
            this.Save()
    }
    static SetMasterEnabled(on, save := true) {
        this.MasterEnabled := !!on
        if save
            this.Save()
    }
    static SetPickupEnabled(on, save := true) {
        this.PickupEnabled := !!on
        this.SyncLegacyPickup()
        if save
            this.Save()
    }
    static SetPickupTrigger(v, save := true) {
        this.PickupTrigger := (StrLower(v) = "always") ? "always" : "recognize"
        this.SyncLegacyPickup()
        if save
            this.Save()
    }
    static SetPickupPress(v, save := true) {
        this.PickupPress := (StrLower(v) = "hold") ? "hold" : "click"
        this.SyncLegacyPickup()
        if save
            this.Save()
    }
    static PickupPressMs() {
        return (this.PickupPress = "hold") ? this.PickupFHoldMs : this.FClickHoldMs
    }
    ; legacy helpers still used by some call sites
    static PickupFPressMs() {
        return this.PickupPressMs()
    }
    static FPressMs() {
        return this.PickupPressMs()
    }
    static SetUiDocked(on, save := true) {
        this.UiDocked := !!on
        if this.UiDocked
            this.UiMode := "docked"
        if save
            this.Save()
    }
    static SetEatRect(x, y, w, h, clientW := 0, clientH := 0, save := true) {
        this.EatX := Integer(x), this.EatY := Integer(y), this.EatW := Integer(w), this.EatH := Integer(h)
        this.NormalizeEatRect(clientW, clientH)
        this.Apply()
        if save
            this.Save()
    }
    static NormalizeEatRect(clientW := 0, clientH := 0) {
        if this.EatW < 8
            this.EatW := 8
        if this.EatH < 8
            this.EatH := 8
        if this.EatX < 0
            this.EatX := 0
        if this.EatY < 0
            this.EatY := 0
        if clientW > 0 {
            if this.EatW > clientW
                this.EatW := clientW
            if this.EatX > clientW - this.EatW
                this.EatX := Max(0, clientW - this.EatW)
        }
        if clientH > 0 {
            if this.EatH > clientH
                this.EatH := clientH
            if this.EatY > clientH - this.EatH
                this.EatY := Max(0, clientH - this.EatH)
        }
    }
    static ClampEatRatio(v) {
        if !IsNumber(v) || v <= 0
            return 0.75
        if v > 1
            return 1
        if v < 0.3
            return 0.3
        return v
    }
    static ClampIconRatio(v, fallback) {
        if !IsNumber(v) || v <= 0
            return fallback
        if v > 1
            return 1
        if v < 0.5
            return 0.5
        return v
    }
    static Apply() {
        IconSearch.RegionRatio := this.RegionRatio
        IconSearch.RegionOffsetY := this.RegionOffsetY
        IconSearch.BugMinRatio := this.BugMinRatio
        IconSearch.FishMinRatio := this.FishMinRatio
        IconSearch.TideMinRatio := this.TideMinRatio
        HungerSearch.RelX := this.EatX
        HungerSearch.RelY := this.EatY
        HungerSearch.RelW := this.EatW
        HungerSearch.RelH := this.EatH
        HungerSearch.MinRatio := this.EatMinRatio
        PickupSearch.MinRatio := this.PickupMinRatio
    }
    static Clamp(ratio) {
        if !IsNumber(ratio) || ratio <= 0
            return 0.33
        if ratio > 1
            return 1
        if ratio < this.MinRatio
            return this.MinRatio
        return ratio
    }
    static Percent() {
        return Integer(Round(this.RegionRatio * 100))
    }

    static Save() {
        this.SyncLegacyPickup()
        IniWrite(Format("{:.4f}", this.RegionRatio), this.Path, "Search", "RegionRatio")
        IniWrite(this.RegionOffsetY, this.Path, "Search", "RegionOffsetY")
        IniWrite(this.ShowOverlay ? "1" : "0", this.Path, "Search", "ShowOverlay")
        IniWrite(this.ShowEatOverlay ? "1" : "0", this.Path, "Search", "ShowEatOverlay")
        IniWrite(this.ScanIntervalMs, this.Path, "Search", "ScanIntervalMs")
        IniWrite(this.EatX, this.Path, "Search", "EatX")
        IniWrite(this.EatY, this.Path, "Search", "EatY")
        IniWrite(this.EatW, this.Path, "Search", "EatW")
        IniWrite(this.EatH, this.Path, "Search", "EatH")
        IniWrite(this.AutoBug ? "1" : "0", this.Path, "Action", "AutoBug")
        IniWrite(this.AutoTide ? "1" : "0", this.Path, "Action", "AutoTide")
        IniWrite(this.AutoFish ? "1" : "0", this.Path, "Action", "AutoFish")
        IniWrite(this.FishHoldMs, this.Path, "Action", "FishHoldMs")
        IniWrite(this.ClickHoldMs, this.Path, "Action", "ClickHoldMs")
        IniWrite(this.AutoF ? "1" : "0", this.Path, "Action", "AutoF")
        IniWrite(this.FMode, this.Path, "Action", "FMode")
        IniWrite(this.FClickHoldMs, this.Path, "Action", "FClickHoldMs")
        IniWrite(this.FHoldMs, this.Path, "Action", "FHoldMs")
        IniWrite(this.PickupFHoldMs, this.Path, "Action", "PickupFHoldMs")
        IniWrite(this.FReleaseMs, this.Path, "Action", "FReleaseMs")
        IniWrite(this.AutoEat ? "1" : "0", this.Path, "Action", "AutoEat")
        IniWrite(this.EatScanMs, this.Path, "Action", "EatScanMs")
        IniWrite(Format("{:.2f}", this.EatMinRatio), this.Path, "Action", "EatMinRatio")
        IniWrite(Format("{:.2f}", this.BugMinRatio), this.Path, "Action", "BugMinRatio")
        IniWrite(Format("{:.2f}", this.FishMinRatio), this.Path, "Action", "FishMinRatio")
        IniWrite(Format("{:.2f}", this.TideMinRatio), this.Path, "Action", "TideMinRatio")
        IniWrite(this.AutoPickup ? "1" : "0", this.Path, "Action", "AutoPickup")
        IniWrite(this.PickupFMode, this.Path, "Action", "PickupFMode")
        IniWrite(this.PickupEnabled ? "1" : "0", this.Path, "Action", "PickupEnabled")
        IniWrite(this.PickupTrigger, this.Path, "Action", "PickupTrigger")
        IniWrite(this.PickupPress, this.Path, "Action", "PickupPress")
        IniWrite(Format("{:.2f}", this.PickupMinRatio), this.Path, "Action", "PickupMinRatio")
        IniWrite(this.ZHoldMs, this.Path, "Action", "ZHoldMs")
        IniWrite(this.MasterEnabled ? "1" : "0", this.Path, "Action", "MasterEnabled")
        IniWrite(this.ActionCooldownMs, this.Path, "Action", "ActionCooldownMs")
        IniWrite(this.UiMode, this.Path, "UI", "UiMode")
        IniWrite((this.UiMode != "settings") ? "1" : "0", this.Path, "UI", "UiSidebar")
        IniWrite(this.UiCompactX, this.Path, "UI", "UiCompactX")
        IniWrite(this.UiCompactY, this.Path, "UI", "UiCompactY")
        IniWrite(this.UiCompactW, this.Path, "UI", "UiCompactW")
        IniWrite(this.UiCompactH, this.Path, "UI", "UiCompactH")
        IniWrite(this.UiSettingsX, this.Path, "UI", "UiSettingsX")
        IniWrite(this.UiSettingsY, this.Path, "UI", "UiSettingsY")
        IniWrite(this.UiSettingsW, this.Path, "UI", "UiSettingsW")
        IniWrite(this.UiSettingsH, this.Path, "UI", "UiSettingsH")
        IniWrite(this.UiCompactX, this.Path, "UI", "UiSidebarX")
        IniWrite(this.UiCompactY, this.Path, "UI", "UiSidebarY")
        IniWrite(this.UiCompactW, this.Path, "UI", "UiSidebarW")
        IniWrite(this.UiCompactH, this.Path, "UI", "UiSidebarH")
        IniWrite(this.UiSettingsX, this.Path, "UI", "UiWinX")
        IniWrite(this.UiSettingsY, this.Path, "UI", "UiWinY")
        IniWrite(this.UiSettingsW, this.Path, "UI", "UiWinW")
        IniWrite(this.UiSettingsH, this.Path, "UI", "UiWinH")
        IniWrite(this.UiDocked ? "1" : "0", this.Path, "UI", "UiDocked")
        IniWrite(this.UiPeekY, this.Path, "UI", "UiPeekY")
        IniWrite(this.UiLastTab, this.Path, "UI", "UiLastTab")
    }

    static SetFromUi(key, value) {
        switch key {
            case "MasterEnabled": this.SetMasterEnabled(value = "1" || value = 1 || value = "true")
            case "AutoBug": this.SetAutoBug(value = "1" || value = 1)
            case "AutoTide": this.SetAutoTide(value = "1" || value = 1)
            case "AutoFish": this.SetAutoFish(value = "1" || value = 1)
            case "AutoEat": this.SetAutoEat(value = "1" || value = 1)
            case "PickupEnabled": this.SetPickupEnabled(value = "1" || value = 1)
            case "PickupTrigger": this.SetPickupTrigger(value)
            case "PickupPress": this.SetPickupPress(value)
            case "AutoF": this.SetPickupEnabled(value = "1" || value = 1), this.SetPickupTrigger("always")
            case "AutoPickup": this.SetPickupEnabled(value = "1" || value = 1), this.SetPickupTrigger("recognize")
            case "ShowOverlay": this.SetShowOverlay(value = "1" || value = 1)
            case "ShowEatOverlay": this.SetShowEatOverlay(value = "1" || value = 1)
            case "FMode": this.SetPickupPress(value)
            case "PickupFMode": this.SetPickupPress(value)
            case "ScanIntervalMs": this.SetScanIntervalMs(Integer(Number(value)))
            case "RegionPct": this.SetRatio(Number(value) / 100)
            case "RegionOffsetY": this.RegionOffsetY := Integer(Number(value)), this.Apply(), this.Save()
            case "ClickHoldMs": this.ClickHoldMs := Max(1, Integer(Number(value))), this.Save()
            case "FishHoldMs": this.FishHoldMs := Max(100, Integer(Number(value))), this.Save()
            case "FClickHoldMs": this.FClickHoldMs := Max(1, Integer(Number(value))), this.Save()
            case "FHoldMs": this.FHoldMs := Max(1, Integer(Number(value))), this.Save()
            case "PickupFHoldMs": this.PickupFHoldMs := Max(1, Integer(Number(value))), this.Save()
            case "FReleaseMs": this.FReleaseMs := Max(1, Integer(Number(value))), this.Save()
            case "ZHoldMs": this.ZHoldMs := Max(1, Integer(Number(value))), this.Save()
            case "EatScanMs": this.EatScanMs := Max(100, Integer(Number(value))), this.Save()
            case "ActionCooldownMs": this.ActionCooldownMs := Max(0, Integer(Number(value))), this.Save()
            case "BugMinRatio": this.BugMinRatio := this.ClampIconRatio(Number(value), 0.96), this.Apply(), this.Save()
            case "FishMinRatio": this.FishMinRatio := this.ClampIconRatio(Number(value), 0.94), this.Apply(), this.Save()
            case "TideMinRatio": this.TideMinRatio := this.ClampIconRatio(Number(value), 0.96), this.Apply(), this.Save()
            case "EatMinRatio": this.EatMinRatio := this.ClampEatRatio(Number(value)), this.Apply(), this.Save()
            case "PickupMinRatio": this.PickupMinRatio := this.ClampIconRatio(Number(value), 0.70), this.Apply(), this.Save()
            case "EatX", "EatY", "EatW", "EatH":
                if key = "EatX"
                    this.EatX := Integer(Number(value))
                else if key = "EatY"
                    this.EatY := Integer(Number(value))
                else if key = "EatW"
                    this.EatW := Integer(Number(value))
                else
                    this.EatH := Integer(Number(value))
                this.NormalizeEatRect()
                this.Apply()
                this.Save()
        }
    }

    static ToUiConfig() {
        return {
            MasterEnabled: this.MasterEnabled ? 1 : 0,
            AutoBug: this.AutoBug ? 1 : 0,
            AutoTide: this.AutoTide ? 1 : 0,
            AutoFish: this.AutoFish ? 1 : 0,
            AutoEat: this.AutoEat ? 1 : 0,
            PickupEnabled: this.PickupEnabled ? 1 : 0,
            PickupTrigger: this.PickupTrigger,
            PickupPress: this.PickupPress,
            ShowOverlay: this.ShowOverlay ? 1 : 0,
            ShowEatOverlay: this.ShowEatOverlay ? 1 : 0,
            ScanIntervalMs: this.ScanIntervalMs,
            RegionPct: this.Percent(),
            RegionOffsetY: this.RegionOffsetY,
            ClickHoldMs: this.ClickHoldMs,
            FishHoldMs: this.FishHoldMs,
            FClickHoldMs: this.FClickHoldMs,
            FHoldMs: this.FHoldMs,
            PickupFHoldMs: this.PickupFHoldMs,
            FReleaseMs: this.FReleaseMs,
            ZHoldMs: this.ZHoldMs,
            EatScanMs: this.EatScanMs,
            ActionCooldownMs: this.ActionCooldownMs,
            BugMinRatio: this.BugMinRatio,
            FishMinRatio: this.FishMinRatio,
            TideMinRatio: this.TideMinRatio,
            EatMinRatio: this.EatMinRatio,
            PickupMinRatio: this.PickupMinRatio,
            EatX: this.EatX,
            EatY: this.EatY,
            EatW: this.EatW,
            EatH: this.EatH
        }
    }
}
