#Requires AutoHotkey v2.0

; 右下角先识别鱼竿图标，确认后再采样圆形非白区域的黄色呼吸深度。
; 无鱼竿 → 绝不因别处黄色触发。
class FishRodSearch {
    static BaseW := 1920
    static BaseH := 1080
    static RelX := 1764
    static RelY := 937
    static RelW := 133
    static RelH := 126
    static WhiteMin := 220
    static RodFile := A_ScriptDir "\assets\fish_rod_icon_match.png"
    static rodCache := 0
    static depthHistory := []
    static missStreak := 0
    static lastDepths := []
    static lastHit := false
    static lastNote := "—"
    static lastRodFound := false
    static lastRodRatio := 0.0

    static Warmup() {
        this.depthHistory := []
        this.missStreak := 0
        this.lastDepths := []
        this.lastHit := false
        this.lastNote := "待命"
        this.lastRodFound := false
        this.lastRodRatio := 0.0
        this.rodCache := 0
        this.LoadRodTemplate()
    }

    static Shutdown() {
        this.Warmup()
        this.rodCache := 0
    }

    static ResetHistory() {
        this.depthHistory := []
        this.missStreak := 0
    }

    static GetRect(info) {
        sx := info.clientW / this.BaseW
        sy := info.clientH / this.BaseH
        x := info.clientX + Integer(Round(this.RelX * sx))
        y := info.clientY + Integer(Round(this.RelY * sy))
        w := Max(8, Integer(Round(this.RelW * sx)))
        h := Max(8, Integer(Round(this.RelH * sy)))
        if x + w > info.clientX + info.clientW
            w := info.clientX + info.clientW - x
        if y + h > info.clientY + info.clientH
            h := info.clientY + info.clientH - y
        cx := x + w / 2
        cy := y + h / 2
        rad := Min(w, h) / 2
        return { x: x, y: y, w: w, h: h, cx: cx, cy: cy, rad: rad }
    }

    static Scan(info) {
        out := { found: false, depths: [], unique: 0, samples: 0, note: "—", rect: 0, rod: false, rodRatio: 0.0 }
        if !info || !info.found {
            this.ResetHistory()
            this.lastRodFound := false
            this.lastNote := "无窗口"
            out.note := this.lastNote
            return out
        }
        rect := this.GetRect(info)
        out.rect := rect
        pBmp := ScreenCapture.CaptureRectBitmap(rect.x, rect.y, rect.w, rect.h)
        if !pBmp {
            this.lastNote := "截图失败"
            out.note := this.lastNote
            return out
        }
        try {
            rodHit := this.MatchRod(pBmp, rect.w, rect.h)
            out.rod := rodHit.found
            out.rodRatio := rodHit.ratio
            this.lastRodFound := rodHit.found
            this.lastRodRatio := rodHit.ratio
            if !rodHit.found {
                this.ResetHistory()
                this.lastHit := false
                this.lastNote := "无鱼竿 " . this.Pct(rodHit.ratio) . "%"
                out.note := this.lastNote
                return out
            }
            ; 有鱼竿后才做黄色深度呼吸检测
            yellow := this.SampleYellow(pBmp, rect)
            out.samples := yellow.samples
            out.depths := yellow.depths
            out.unique := yellow.unique
            out.found := yellow.found
            this.lastHit := yellow.found
            this.lastNote := "竿" . this.Pct(rodHit.ratio) . "% " . yellow.note
            out.note := this.lastNote
            return out
        } finally {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
    }

    static Pct(v) {
        return Integer(Round((IsNumber(v) ? v : 0) * 100))
    }

    static SampleYellow(pBmp, rect) {
        res := { found: false, samples: 0, depths: [], unique: 0, note: "—" }
        bits := IconSearch.Lock(pBmp, rect.w, rect.h)
        if !bits {
            res.note := "锁图失败"
            return res
        }
        depths := Map()
        samplesOk := 0
        try {
            rad2 := rect.rad * rect.rad
            n := Max(8, Integer(AppConfig.FishRodSamples))
            loop n {
                ang := Random() * 6.28318530718
                rr := Sqrt(Random()) * (rect.rad - 1)
                lx := Integer(rect.w / 2 + Cos(ang) * rr)
                ly := Integer(rect.h / 2 + Sin(ang) * rr)
                if lx < 0 || ly < 0 || lx >= rect.w || ly >= rect.h
                    continue
                dx := lx - rect.w / 2
                dy := ly - rect.h / 2
                if dx * dx + dy * dy > rad2
                    continue
                col := IconSearch.GetPixel(bits, lx, ly)
                if this.IsNearWhite(col)
                    continue
                d := this.ClassifyDepth(col)
                if d < 0
                    continue
                samplesOk += 1
                depths[d] := (depths.Has(d) ? depths[d] : 0) + 1
            }
        } finally {
            IconSearch.Unlock(pBmp, bits)
        }
        res.samples := samplesOk
        depthList := []
        for d, _ in depths
            depthList.Push(Integer(d))
        res.depths := depthList
        this.lastDepths := depthList

        if samplesOk < 1 || depthList.Length < 1 {
            this.missStreak += 1
            if this.missStreak >= Max(1, Integer(AppConfig.FishRodMissClear))
                this.ResetHistory()
            res.note := "无黄样"
            res.unique := this.UniqueCount()
            return res
        }

        dominant := this.DominantDepth(depths)
        this.missStreak := 0
        this.depthHistory.Push(dominant)
        while this.depthHistory.Length > Max(3, Integer(AppConfig.FishRodHistory))
            this.depthHistory.RemoveAt(1)

        uniq := this.UniqueCount()
        res.unique := uniq
        need := Max(2, Integer(AppConfig.FishRodDepthsNeeded))
        if this.depthHistory.Length >= need && uniq >= need {
            res.found := true
            res.note := "深度" . uniq . "/" . need . " 触发"
        } else {
            res.note := "深度" . uniq . "/" . need . " @" . dominant
        }
        return res
    }

    static DominantDepth(depthMap) {
        bestD := -1
        bestN := -1
        for d, cnt in depthMap {
            di := Integer(d)
            c := Integer(cnt)
            if c > bestN || (c = bestN && di > bestD) {
                bestN := c
                bestD := di
            }
        }
        return bestD
    }

    static UniqueCount() {
        seen := Map()
        for d in this.depthHistory
            seen[d] := true
        n := 0
        for d, _ in seen
            n += 1
        return n
    }

    static IsNearWhite(col) {
        t := this.WhiteMin
        return col.r >= t && col.g >= t && col.b >= t
    }

    static ClassifyDepth(col) {
        r := col.r, g := col.g, b := col.b
        if b > 120
            return -1
        if r < 28 || g < 28
            return -1
        if (r + g) < b * 2 + 30
            return -1
        if r < 40 && g > r + 25
            return -1
        mean := (r + g) / 2
        dr := r - 183, dg := g - 176, db := b - 38
        dist := Sqrt(dr * dr + dg * dg + db * db)
        if dist > 160 && mean > 120
            return -1
        if mean >= 155
            return 4
        if mean >= 130
            return 3
        if mean >= 105
            return 2
        if mean >= 80
            return 1
        return 0
    }

    ; ---- 鱼竿模板（白色鱼竿，非金色锚点）----
    static LoadRodTemplate() {
        path := this.RodFile
        if !FileExist(path)
            return { error: "missing" }
        if DllCall("gdiplus\GdipLoadImageFromFile", "wstr", path, "ptr*", &pBmp := 0) || !pBmp
            return { error: "load" }
        DllCall("gdiplus\GdipGetImageWidth", "ptr", pBmp, "uint*", &w := 0)
        DllCall("gdiplus\GdipGetImageHeight", "ptr", pBmp, "uint*", &h := 0)
        bits := IconSearch.Lock(pBmp, w, h)
        if !bits {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
            return { error: "lock" }
        }
        samples := []
        anchors := []
        try {
            mask := Buffer(w * h, 0)
            loop h {
                ty := A_Index - 1
                loop w {
                    tx := A_Index - 1
                    col := IconSearch.GetPixel(bits, tx, ty)
                    if IconSearch.IsMagenta(col)
                        continue
                    NumPut("uchar", 1, mask, ty * w + tx)
                }
            }
            ; 轻度腐蚀 1 次，保留细鱼竿
            next := Buffer(w * h, 0)
            loop h {
                ty := A_Index - 1
                loop w {
                    tx := A_Index - 1
                    if !NumGet(mask, ty * w + tx, "uchar")
                        continue
                    if ty = 0 || tx = 0 || ty = h - 1 || tx = w - 1
                        continue
                    if NumGet(mask, (ty - 1) * w + tx, "uchar")
                        && NumGet(mask, (ty + 1) * w + tx, "uchar")
                        && NumGet(mask, ty * w + tx - 1, "uchar")
                        && NumGet(mask, ty * w + tx + 1, "uchar")
                        NumPut("uchar", 1, next, ty * w + tx)
                }
            }
            loop w * h
                NumPut("uchar", NumGet(next, A_Index - 1, "uchar"), mask, A_Index - 1)

            step := 2
            ty := 0
            while ty < h {
                tx := 0
                while tx < w {
                    if NumGet(mask, ty * w + tx, "uchar") {
                        col := IconSearch.GetPixel(bits, tx, ty)
                        samples.Push({ dx: tx, dy: ty, r: col.r, g: col.g, b: col.b })
                    }
                    tx += step
                }
                ty += step
            }
            ; 锚点：偏亮的非品红点（鱼竿米白）+ 卷线器深色点
            bright := []
            dark := []
            loop h {
                ty := A_Index - 1
                loop w {
                    tx := A_Index - 1
                    if !NumGet(mask, ty * w + tx, "uchar")
                        continue
                    col := IconSearch.GetPixel(bits, tx, ty)
                    if col.r >= 180 && col.g >= 180 && col.b >= 150
                        bright.Push({ dx: tx, dy: ty, r: col.r, g: col.g, b: col.b })
                    else if col.r < 90 && col.g < 80 && col.b < 70
                        dark.Push({ dx: tx, dy: ty, r: col.r, g: col.g, b: col.b })
                }
            }
            anchors := this.PickSpaced(bright, 3)
            for a in this.PickSpaced(dark, 1)
                anchors.Push(a)
            if anchors.Length < 2 && samples.Length >= 2 {
                anchors := [samples[1], samples[Integer(samples.Length / 2) + 1]]
            }
        } finally {
            IconSearch.Unlock(pBmp, bits)
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        if samples.Length < 4 || anchors.Length < 1
            return { error: "empty" }
        this.rodCache := { w: w, h: h, anchors: anchors, samples: samples }
        return this.rodCache
    }

    static PickSpaced(pts, n) {
        picked := []
        for pt in pts {
            tooClose := false
            for have in picked {
                if Abs(pt.dx - have.dx) <= 5 && Abs(pt.dy - have.dy) <= 5 {
                    tooClose := true
                    break
                }
            }
            if tooClose
                continue
            picked.Push(pt)
            if picked.Length >= n
                break
        }
        return picked
    }

    static MatchRod(pBmp, sw, sh) {
        tmpl := this.rodCache
        if !tmpl || !tmpl.HasProp("w") {
            tmpl := this.LoadRodTemplate()
            if tmpl.HasProp("error")
                return { found: false, ratio: 0.0, error: tmpl.error }
        }
        if sw < tmpl.w || sh < tmpl.h
            return { found: false, ratio: 0.0 }
        bits := IconSearch.Lock(pBmp, sw, sh)
        if !bits
            return { found: false, ratio: 0.0 }
        try {
            minRatio := Number(AppConfig.FishRodMinRatio)
            ; 鱼竿区域小，步长 2
            best := IconSearch.SearchLocked(bits, sw, sh, tmpl, 0, 0, minRatio)
            ; SearchLocked 提前返回时已 found；否则带 best ratio
            if !best.HasProp("ratio")
                best.ratio := 0.0
            ; 强制用更松的判定时，也返回 best
            if !best.found && best.ratio >= minRatio
                best.found := true
            return { found: !!best.found, ratio: best.ratio }
        } finally {
            IconSearch.Unlock(pBmp, bits)
        }
    }
}

; 色块更新：钓鱼增高识别区内目标色；调用方需先确认右下角鱼竿（与竿色同门控）
class FishColorBlockSearch {
    ; #daa932, #f3d568, #6d583b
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

    static Scan(info) {
        out := { found: false, count: 0, need: 2, hits: [], note: "—", pct: 0 }
        need := Max(1, Min(3, Integer(AppConfig.FishColorNeedN)))
        out.need := need
        if !info || !info.found {
            this.lastHit := false
            this.lastNote := "无窗口"
            this.lastCount := 0
            this.lastHits := []
            out.note := this.lastNote
            return out
        }
        rect := IconSearch.GetFishSearchRect(info)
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
                simPct := Max(50, Min(100, Integer(AppConfig.FishColorSimilarity)))
                ; 相似度 100% = 欧氏距离 0；50% ≈ 允许较大色差。maxDist = (100-sim)/100 * 255*√3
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

    static JoinHits(hits) {
        if hits.Length < 1
            return "无"
        s := hits[1]
        i := 2
        while i <= hits.Length {
            s .= "+" . hits[i]
            i += 1
        }
        return s
    }
}


; 捕虫/赶海共用色块：中心 33% 区，无需鱼竿；默认三色齐备才触发单击
class BugTideColorBlockSearch {
    static Targets := FishColorBlockSearch.Targets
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
        hitStr := cnt > 0 ? FishColorBlockSearch.JoinHits(hits) : "无"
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


;; 鱼线拉扯：大区域色块存在即触发（非线状连通）；同帧红优先，尽早退出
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
