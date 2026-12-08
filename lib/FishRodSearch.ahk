#Requires AutoHotkey v2.0

; 捕虫/赶海色块（钓鱼咬钩已迁至 OpenCV FishingVision，不再使用竿色/色块起竿）
class BugTideColorBlockSearch {
    static Targets := [
        { name: "金A", r: 0xDA, g: 0xA9, b: 0x32 },
        { name: "金B", r: 0xF3, g: 0xD5, b: 0x68 },
        { name: "棕", r: 0x6D, g: 0x58, b: 0x3B }
    ]
    static MinPixelsPerColor := 5
    static SampleStep := 3
    static lastHit := false
    static lastNote := "—"
    static lastCount := 0
    static lastHits := []

    static Warmup() {
        this.lastHit := false
        this.lastNote := "待命"
        this.lastCount := 0
        this.lastHits := []
    }

    static Shutdown() {
        this.Warmup()
    }

    static JoinHits(hits) {
        out := ""
        for i, name in hits {
            if i > 1
                out .= "/"
            out .= name
        }
        return out
    }

    static Scan(info) {
        out := { found: false, count: 0, need: 3, hits: [], note: "—", pct: 0 }
        need := Max(1, Min(3, Integer(AppConfig.BugTideColorNeedN)))
        out.need := need
        if !info || !info.found {
            this.lastHit := false
            this.lastNote := "无窗口"
            this.lastCount := 0
            this.lastHits := []
            out.note := this.lastNote
            return out
        }
        rect := IconSearch.GetSearchRect(info)
        pBmp := ScreenCapture.CaptureRectBitmap(rect.x, rect.y, rect.w, rect.h)
        if !pBmp {
            this.lastNote := "截图失败"
            out.note := this.lastNote
            return out
        }
        counts := [0, 0, 0]
        try {
            bits := IconSearch.Lock(pBmp, rect.w, rect.h)
            if !bits {
                this.lastNote := "锁图失败"
                out.note := this.lastNote
                return out
            }
            try {
                simPct := Max(50, Min(100, Integer(AppConfig.BugTideColorSimilarity)))
                maxDist := ((100 - simPct) / 100.0) * 441.67
                step := this.SampleStep
                y := 0
                while y < rect.h {
                    x := 0
                    while x < rect.w {
                        col := IconSearch.GetPixel(bits, x, y)
                        ti := 1
                        while ti <= this.Targets.Length {
                            tg := this.Targets[ti]
                            dr := col.r - tg.r
                            dg := col.g - tg.g
                            db := col.b - tg.b
                            dist := Sqrt(dr * dr + dg * dg + db * db)
                            if dist <= maxDist
                                counts[ti] += 1
                            ti += 1
                        }
                        x += step
                    }
                    y += step
                }
            } finally {
                IconSearch.Unlock(pBmp, bits)
            }
        } finally {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }

        hits := []
        minPx := this.MinPixelsPerColor
        i := 1
        while i <= this.Targets.Length {
            if counts[i] >= minPx
                hits.Push(this.Targets[i].name)
            i += 1
        }
        cnt := hits.Length
        out.count := cnt
        out.hits := hits
        this.lastCount := cnt
        this.lastHits := hits.Clone()
        hitStr := cnt > 0 ? this.JoinHits(hits) : "无"
        if cnt >= need {
            this.lastHit := true
            this.lastNote := hitStr . " " . cnt . "/" . need
            out.found := true
            out.note := this.lastNote
            out.pct := 100
        } else {
            this.lastHit := false
            this.lastNote := hitStr . " " . cnt . "/" . need
            out.note := this.lastNote
            out.pct := Integer(Round(cnt * 100 / need))
        }
        return out
    }
}


;; 鱼线拉扯（v1.0.3）：大区域色块存在即触发；同帧红优先，尽早退出
;; 见红(#ff5f57) → 松开；无红 → 按住。咬钩起竿改由 OpenCV。
class FishLineSearch {
    ; #fffdee 安全, #fffc7f 警告, #ff5f57 危险
    static Safe := { name: "安全", r: 0xFF, g: 0xFD, b: 0xEE, level: 1 }
    static Warn := { name: "警告", r: 0xFF, g: 0xFC, b: 0x7F, level: 2 }
    static Danger := { name: "危险", r: 0xFF, g: 0x5F, b: 0x57, level: 3 }
    static SampleStep := 6
    static MinPixels := 1
    static lastNote := "—"
    static lastLevel := 0
    static lastFound := false

    static Warmup() {
        this.lastNote := "待命"
        this.lastLevel := 0
        this.lastFound := false
    }

    static Shutdown() {
        this.Warmup()
    }

    static GetLineSearchRect(info) {
        ; 仅扫用户可调的钓鱼识别框（RegionRatio + 偏移 + 鱼区增高），非全屏
        return IconSearch.GetFishSearchRect(info)
    }

    static Scan(info) {
        out := { found: false, level: 0, name: "无", note: "—", run: 0, pct: 0 }
        if !info || !info.found {
            this.lastFound := false
            this.lastLevel := 0
            this.lastNote := "无窗口"
            out.note := this.lastNote
            return out
        }
        rect := this.GetLineSearchRect(info)
        pBmp := ScreenCapture.CaptureRectBitmap(rect.x, rect.y, rect.w, rect.h)
        if !pBmp {
            this.lastNote := "截图失败"
            out.note := this.lastNote
            return out
        }
        simPct := Max(50, Min(100, Integer(AppConfig.FishLineSimilarity)))
        maxDist := ((100 - simPct) / 100.0) * 441.67
        maxDist2 := maxDist * maxDist
        minPx := this.MinPixels
        step := this.SampleStep
        drR := this.Danger.r, drG := this.Danger.g, drB := this.Danger.b
        wrR := this.Warn.r, wrG := this.Warn.g, wrB := this.Warn.b
        srR := this.Safe.r, srG := this.Safe.g, srB := this.Safe.b
        cntR := 0, cntY := 0, cntW := 0
        earlyRed := false
        try {
            bits := IconSearch.Lock(pBmp, rect.w, rect.h)
            if !bits {
                this.lastNote := "锁图失败"
                out.note := this.lastNote
                return out
            }
            try {
                stride := bits.stride
                scan0 := bits.scan0
                y := 0
                while y < rect.h && !earlyRed {
                    row := y * stride
                    x := 0
                    while x < rect.w {
                        off := row + x * 4
                        b := NumGet(scan0, off, "uchar")
                        g := NumGet(scan0, off + 1, "uchar")
                        r := NumGet(scan0, off + 2, "uchar")
                        d0 := r - drR, d1 := g - drG, d2 := b - drB
                        if (d0 * d0 + d1 * d1 + d2 * d2) <= maxDist2 {
                            cntR += 1
                            if cntR >= minPx {
                                earlyRed := true
                                break
                            }
                        } else {
                            d0 := r - wrR, d1 := g - wrG, d2 := b - wrB
                            if (d0 * d0 + d1 * d1 + d2 * d2) <= maxDist2 {
                                cntY += 1
                            } else {
                                d0 := r - srR, d1 := g - srG, d2 := b - srB
                                if (d0 * d0 + d1 * d1 + d2 * d2) <= maxDist2
                                    cntW += 1
                            }
                        }
                        x += step
                    }
                    y += step
                }
            } finally {
                IconSearch.Unlock(pBmp, bits)
            }
        } finally {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }

        if earlyRed || cntR >= minPx {
            lv := 3, name := "危险", n := cntR
        } else if cntY >= minPx {
            lv := 2, name := "警告", n := cntY
        } else if cntW >= minPx {
            lv := 1, name := "安全", n := cntW
        } else {
            this.lastFound := false
            this.lastLevel := 0
            this.lastNote := "无色块"
            out.note := this.lastNote
            return out
        }
        out.found := true
        out.level := lv
        out.name := name
        out.note := name . " px" . n
        out.pct := lv = 3 ? 100 : (lv = 2 ? 70 : 40)
        out.run := n
        this.lastFound := true
        this.lastLevel := lv
        this.lastNote := out.note
        return out
    }
}
