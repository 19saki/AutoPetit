#Requires AutoHotkey v2.0

; 在客户区截图（物理像素）上找图，避开 AHK ImageSearch 与 125% DPI 的尺寸不一致。
class IconSearch {
    static MinRatio := 0.96
    static BugMinRatio := 0.96
    static FishMinRatio := 0.94
    static TideMinRatio := 0.96
    static AnchorVar := 40
    static SampleVar := 32
    static RegionRatio := 0.33
    static RegionOffsetY := -70
    static FishRegionHScale := 1.60
    static FishRegionExtraDown := 90
    static ScanStep := 3
    static SampleStep := 3
    static BugFile := A_ScriptDir "\assets\bug_icon_match.png"
    static FishFile := A_ScriptDir "\assets\fish_icon_match.png"
    static TideFile := A_ScriptDir "\assets\tide_icon_match.png"
    static cache := Map()

    static GetSearchRect(info) {
        w := Integer(info.clientW * this.RegionRatio)
        h := Integer(info.clientH * this.RegionRatio)
        if w < 1
            w := info.clientW
        if h < 1
            h := info.clientH
        if w > info.clientW
            w := info.clientW
        if h > info.clientH
            h := info.clientH
        x := info.clientX + (info.clientW - w) // 2
        ; RegionOffsetY 为负表示整体上移（物理像素）
        y := info.clientY + (info.clientH - h) // 2 + this.RegionOffsetY

        left := info.clientX
        top := info.clientY
        right := info.clientX + info.clientW
        bottom := info.clientY + info.clientH

        if x < left
            x := left
        if x + w > right
            x := right - w
        if x < left {
            x := left
            w := info.clientW
        }

        if y < top
            y := top
        if y + h > bottom
            y := bottom - h
        if y < top {
            y := top
            h := info.clientH
        }
        return { x: x, y: y, w: w, h: h }
    }

    ; 钓鱼专用：更高的搜索框，容纳咬钩上下弹跳；不影响捕虫/赶海用的 GetSearchRect
    static GetFishSearchRect(info) {
        base := this.GetSearchRect(info)
        scale := Number(this.FishRegionHScale)
        if scale < 1
            scale := 1
        extra := Integer(this.FishRegionExtraDown)
        h := Integer(base.h * scale) + extra
        if h > info.clientH
            h := info.clientH
        w := base.w
        x := base.x
        ; 以原框中心为基准，额外高度主要向下延伸，同时略向上扩展
        baseCy := base.y + base.h // 2
        y := baseCy - h // 2
        ; 略向下偏，咬钩多在浮漂下方弹
        y := y + extra // 4
        top := info.clientY
        bottom := info.clientY + info.clientH
        if y < top
            y := top
        if y + h > bottom
            y := bottom - h
        if y < top {
            y := top
            h := info.clientH
        }
        return { x: x, y: y, w: w, h: h }
    }

    static Warmup() {
        this.LoadTemplate(this.BugFile)
        this.LoadTemplate(this.FishFile)
        this.LoadTemplate(this.TideFile)
    }

    ; 金色徽章粗筛（从三模板非品红像素标定）：R170-255 G130-220 B20-130，且偏黄
    static GoldRMin := 170
    static GoldRMax := 255
    static GoldGMin := 130
    static GoldGMax := 220
    static GoldBMin := 20
    static GoldBMax := 130
    static GoldStep := 5

    static Scan(info) {
        empty := { found: false, x: 0, y: 0, error: "", ratio: 0, minRatio: 0 }
        result := { bug: empty.Clone(), fish: empty.Clone(), tide: empty.Clone(), rect: 0, fishRect: 0, ms: 0, gold: false, goldSkip: false }
        if !info.found
            return result
        baseRect := this.GetSearchRect(info)
        fishRect := this.GetFishSearchRect(info)
        ; 取并集截图：捕虫/赶海仍只在 baseRect 内搜；钓鱼在更高的 fishRect 内搜
        ux := Min(baseRect.x, fishRect.x)
        uy := Min(baseRect.y, fishRect.y)
        ur := Max(baseRect.x + baseRect.w, fishRect.x + fishRect.w)
        ub := Max(baseRect.y + baseRect.h, fishRect.y + fishRect.h)
        union := { x: ux, y: uy, w: ur - ux, h: ub - uy }
        result.rect := baseRect
        result.fishRect := fishRect
        start := A_TickCount
        pBmp := ScreenCapture.CaptureRectBitmap(union.x, union.y, union.w, union.h)
        if !pBmp {
            result.ms := A_TickCount - start
            return result
        }
        try {
            if !this.HasGoldInBitmap(pBmp) {
                result.gold := false
                result.goldSkip := true
                result.bug.minRatio := this.BugMinRatio
                result.fish.minRatio := this.FishMinRatio
                result.tide.minRatio := this.TideMinRatio
            } else {
                result.gold := true
                bits := this.Lock(pBmp, union.w, union.h)
                if bits {
                    try {
                        result.bug := this.SearchInSubRect(bits, union, baseRect, this.LoadTemplate(this.BugFile), this.BugMinRatio)
                        result.tide := this.SearchInSubRect(bits, union, baseRect, this.LoadTemplate(this.TideFile), this.TideMinRatio)
                        result.fish := this.SearchInSubRect(bits, union, fishRect, this.LoadTemplate(this.FishFile), this.FishMinRatio)
                    } finally {
                        this.Unlock(pBmp, bits)
                    }
                }
            }
        } finally {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        result.ms := A_TickCount - start
        return result
    }

    ; 在并集位图的子矩形内搜索；返回屏幕坐标，并始终带上最佳 ratio/x/y（便于抖动软跟踪）
    static SearchInSubRect(bits, union, sub, tmpl, minRatio) {
        result := { found: false, x: 0, y: 0, error: "", ratio: 0, minRatio: minRatio }
        if tmpl.HasProp("error") {
            result.error := tmpl.error
            return result
        }
        ; 构造仅覆盖 sub 的虚拟锁定视图：通过偏移原点调用 SearchLocked
        ; SearchLocked 在整张 bits 上扫，需限制到 sub —— 用裁剪扫描实现
        return this.SearchLockedClipped(bits, union.w, union.h, tmpl, union.x, union.y, sub, minRatio)
    }

    static SearchLockedClipped(sBits, sw, sh, tmpl, originX, originY, clip, minRatio) {
        result := { found: false, x: 0, y: 0, error: "", ratio: 0, minRatio: minRatio }
        if tmpl.HasProp("error") {
            result.error := tmpl.error
            return result
        }
        if sw < tmpl.w || sh < tmpl.h
            return result
        scan0 := sBits.scan0
        stride := sBits.stride
        aVar := this.AnchorVar
        sVar := this.SampleVar
        step := this.ScanStep
        tw := tmpl.w
        th := tmpl.h
        ; clip 相对 union 的本地范围
        x0 := Max(0, clip.x - originX)
        y0 := Max(0, clip.y - originY)
        x1 := Min(sw - tw, clip.x + clip.w - originX - tw)
        y1 := Min(sh - th, clip.y + clip.h - originY - th)
        if x1 < x0 || y1 < y0
            return result
        anchors := tmpl.anchors
        samples := tmpl.samples
        sampleCount := samples.Length
        first := anchors[1]
        fdx := first.dx
        fdy := first.dy
        fr := first.r
        fg := first.g
        fb := first.b
        bestRatio := 0.0
        bestX := 0
        bestY := 0
        sy := y0
        while sy <= y1 {
            rowOff := (sy + fdy) * stride
            sx := x0
            while sx <= x1 {
                off := rowOff + (sx + fdx) * 4
                b := NumGet(scan0, off, "uchar")
                g := NumGet(scan0, off + 1, "uchar")
                r := NumGet(scan0, off + 2, "uchar")
                if Abs(r - fr) <= aVar && Abs(g - fg) <= aVar && Abs(b - fb) <= aVar
                    && this.AnchorsMatch(scan0, stride, sx, sy, anchors, aVar) {
                    ratio := this.SampleRatio(scan0, stride, sx, sy, samples, sampleCount, sVar)
                    if ratio > bestRatio {
                        bestRatio := ratio
                        bestX := sx
                        bestY := sy
                    }
                    if ratio >= 0.80 {
                        refined := this.RefineAround(scan0, stride, sx, sy, x1, y1, samples, sampleCount, sVar, originX, originY)
                        if refined.ratio > bestRatio {
                            bestRatio := refined.ratio
                            bestX := refined.sx
                            bestY := refined.sy
                        }
                    }
                    if bestRatio >= minRatio {
                        return { found: true, x: originX + bestX, y: originY + bestY, error: "", ratio: bestRatio, minRatio: minRatio }
                    }
                }
                sx += step
            }
            sy += step
        }
        result.ratio := bestRatio
        if bestRatio > 0 {
            result.x := originX + bestX
            result.y := originY + bestY
        }
        if bestRatio >= minRatio
            result.found := true
        return result
    }

    static HasGoldInBitmap(pBmp) {
        DllCall("gdiplus\GdipGetImageWidth", "ptr", pBmp, "uint*", &w := 0)
        DllCall("gdiplus\GdipGetImageHeight", "ptr", pBmp, "uint*", &h := 0)
        if w < 1 || h < 1
            return false
        bits := this.Lock(pBmp, w, h)
        if !bits
            return false
        try {
            scan0 := bits.scan0
            stride := bits.stride
            step := this.GoldStep
            y := 0
            while y < h {
                row := y * stride
                x := 0
                while x < w {
                    off := row + x * 4
                    b := NumGet(scan0, off, "uchar")
                    g := NumGet(scan0, off + 1, "uchar")
                    r := NumGet(scan0, off + 2, "uchar")
                    if r >= this.GoldRMin && r <= this.GoldRMax
                        && g >= this.GoldGMin && g <= this.GoldGMax
                        && b >= this.GoldBMin && b <= this.GoldBMax
                        && r >= g + 10 && g >= b + 20
                        return true
                    x += step
                }
                y += step
            }
            return false
        } finally {
            this.Unlock(pBmp, bits)
        }
    }

    static LoadTemplate(path) {
        if this.cache.Has(path)
            return this.cache[path]
        if !FileExist(path)
            return { error: "missing" }
        if DllCall("gdiplus\GdipLoadImageFromFile", "wstr", path, "ptr*", &pBmp := 0) || !pBmp
            return { error: "load" }
        DllCall("gdiplus\GdipGetImageWidth", "ptr", pBmp, "uint*", &w := 0)
        DllCall("gdiplus\GdipGetImageHeight", "ptr", pBmp, "uint*", &h := 0)
        bits := this.Lock(pBmp, w, h)
        if !bits {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
            return { error: "lock" }
        }
        try {
            mask := this.BuildMask(bits, w, h)
            this.ErodeMask(mask, w, h, 3)
            anchors := this.PickAnchors(bits, mask, w, h)
            samples := this.PickSamples(bits, mask, w, h)
        } finally {
            this.Unlock(pBmp, bits)
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        if !anchors.Length || !samples.Length
            return { error: "empty" }
        item := { w: w, h: h, anchors: anchors, samples: samples }
        this.cache[path] := item
        return item
    }

    static BuildMask(bits, w, h) {
        mask := Buffer(w * h, 0)
        loop h {
            ty := A_Index - 1
            loop w {
                tx := A_Index - 1
                col := this.GetPixel(bits, tx, ty)
                if !this.IsMagenta(col)
                    NumPut("uchar", 1, mask, ty * w + tx)
            }
        }
        return mask
    }

    static ErodeMask(mask, w, h, times) {
        loop times {
            next := Buffer(w * h, 0)
            loop h {
                ty := A_Index - 1
                loop w {
                    tx := A_Index - 1
                    if !NumGet(mask, ty * w + tx, "uchar")
                        continue
                    if ty = 0 || tx = 0 || ty = h - 1 || tx = w - 1
                        continue
                    if !NumGet(mask, (ty - 1) * w + tx, "uchar")
                        || !NumGet(mask, (ty + 1) * w + tx, "uchar")
                        || !NumGet(mask, ty * w + tx - 1, "uchar")
                        || !NumGet(mask, ty * w + tx + 1, "uchar")
                        continue
                    NumPut("uchar", 1, next, ty * w + tx)
                }
            }
            loop w * h
                NumPut("uchar", NumGet(next, A_Index - 1, "uchar"), mask, A_Index - 1)
        }
    }

    static PickAnchors(bits, mask, w, h) {
        gold := []
        cx := w // 2
        cy := Integer(h * 0.32)
        loop h {
            ty := A_Index - 1
            loop w {
                tx := A_Index - 1
                if !NumGet(mask, ty * w + tx, "uchar")
                    continue
                col := this.GetPixel(bits, tx, ty)
                if col.r > 180 && col.g > 140 && col.b < 110
                    gold.Push({ dx: tx, dy: ty, r: col.r, g: col.g, b: col.b, dist: (tx - cx) ** 2 + (ty - cy) ** 2 })
            }
        }
        picked := []
        loop 4 {
            best := 0
            bestDist := 1.0e18
            for pt in gold {
                tooClose := false
                for have in picked {
                    if Abs(pt.dx - have.dx) <= 4 && Abs(pt.dy - have.dy) <= 4 {
                        tooClose := true
                        break
                    }
                }
                if tooClose
                    continue
                if pt.dist < bestDist {
                    bestDist := pt.dist
                    best := pt
                }
            }
            if !best
                break
            picked.Push({ dx: best.dx, dy: best.dy, r: best.r, g: best.g, b: best.b })
        }
        return picked
    }

    static PickSamples(bits, mask, w, h) {
        samples := []
        ty := 0
        while ty < h {
            tx := 0
            while tx < w {
                if NumGet(mask, ty * w + tx, "uchar") {
                    col := this.GetPixel(bits, tx, ty)
                    samples.Push({ dx: tx, dy: ty, r: col.r, g: col.g, b: col.b })
                }
                tx += this.SampleStep
            }
            ty += this.SampleStep
        }
        return samples
    }

    static FindAllInBitmap(pScreen, originX, originY) {
        empty := { found: false, x: 0, y: 0, error: "", ratio: 0, minRatio: 0 }
        DllCall("gdiplus\GdipGetImageWidth", "ptr", pScreen, "uint*", &sw := 0)
        DllCall("gdiplus\GdipGetImageHeight", "ptr", pScreen, "uint*", &sh := 0)
        sBits := this.Lock(pScreen, sw, sh)
        if !sBits
            return { bug: empty.Clone(), fish: empty.Clone(), tide: empty.Clone() }
        try {
            return {
                bug: this.SearchLocked(sBits, sw, sh, this.LoadTemplate(this.BugFile), originX, originY, this.BugMinRatio),
                fish: this.SearchLocked(sBits, sw, sh, this.LoadTemplate(this.FishFile), originX, originY, this.FishMinRatio),
                tide: this.SearchLocked(sBits, sw, sh, this.LoadTemplate(this.TideFile), originX, originY, this.TideMinRatio)
            }
        } finally {
            this.Unlock(pScreen, sBits)
        }
    }

    static SearchLocked(sBits, sw, sh, tmpl, originX, originY, minRatio) {
        result := { found: false, x: 0, y: 0, error: "", ratio: 0, minRatio: minRatio }
        if tmpl.HasProp("error") {
            result.error := tmpl.error
            return result
        }
        if sw < tmpl.w || sh < tmpl.h
            return result
        scan0 := sBits.scan0
        stride := sBits.stride
        aVar := this.AnchorVar
        sVar := this.SampleVar
        step := this.ScanStep
        tw := tmpl.w
        th := tmpl.h
        maxX := sw - tw
        maxY := sh - th
        anchors := tmpl.anchors
        samples := tmpl.samples
        sampleCount := samples.Length
        first := anchors[1]
        fdx := first.dx
        fdy := first.dy
        fr := first.r
        fg := first.g
        fb := first.b
        bestRatio := 0.0
        bestX := 0
        bestY := 0
        sy := 0
        while sy <= maxY {
            rowOff := (sy + fdy) * stride
            sx := 0
            while sx <= maxX {
                off := rowOff + (sx + fdx) * 4
                b := NumGet(scan0, off, "uchar")
                g := NumGet(scan0, off + 1, "uchar")
                r := NumGet(scan0, off + 2, "uchar")
                if Abs(r - fr) <= aVar && Abs(g - fg) <= aVar && Abs(b - fb) <= aVar
                    && this.AnchorsMatch(scan0, stride, sx, sy, anchors, aVar) {
                    ratio := this.SampleRatio(scan0, stride, sx, sy, samples, sampleCount, sVar)
                    if ratio > bestRatio {
                        bestRatio := ratio
                        bestX := sx
                        bestY := sy
                    }
                    if ratio >= 0.80 {
                        refined := this.RefineAround(scan0, stride, sx, sy, maxX, maxY, samples, sampleCount, sVar, originX, originY)
                        if refined.ratio > bestRatio {
                            bestRatio := refined.ratio
                            bestX := refined.sx
                            bestY := refined.sy
                        }
                    }
                    if bestRatio >= minRatio {
                        return { found: true, x: originX + bestX, y: originY + bestY, error: "", ratio: bestRatio, minRatio: minRatio }
                    }
                }
                sx += step
            }
            sy += step
        }
        result.ratio := bestRatio
        if bestRatio > 0 {
            result.x := originX + bestX
            result.y := originY + bestY
        }
        if bestRatio >= minRatio {
            result.found := true
        }
        return result
    }

    static RefineAround(scan0, stride, sx, sy, maxX, maxY, samples, sampleCount, sVar, originX, originY) {
        bestRatio := -1.0
        bestX := sx
        bestY := sy
        dx := -2
        while dx <= 2 {
            dy := -2
            while dy <= 2 {
                x := sx + dx
                y := sy + dy
                if x >= 0 && y >= 0 && x <= maxX && y <= maxY {
                    ratio := this.SampleRatio(scan0, stride, x, y, samples, sampleCount, sVar)
                    if ratio > bestRatio {
                        bestRatio := ratio
                        bestX := x
                        bestY := y
                    }
                }
                dy += 1
            }
            dx += 1
        }
        if bestRatio < 0
            bestRatio := 0
        return { found: false, x: originX + bestX, y: originY + bestY, sx: bestX, sy: bestY, error: "", ratio: bestRatio }
    }

    static AnchorsMatch(scan0, stride, sx, sy, anchors, var) {
        for a in anchors {
            off := (sy + a.dy) * stride + (sx + a.dx) * 4
            b := NumGet(scan0, off, "uchar")
            g := NumGet(scan0, off + 1, "uchar")
            r := NumGet(scan0, off + 2, "uchar")
            if Abs(r - a.r) > var || Abs(g - a.g) > var || Abs(b - a.b) > var
                return false
        }
        return true
    }

    static SampleRatio(scan0, stride, sx, sy, samples, sampleCount, var) {
        ; 完整计分，不因达不到阈值提前返回 0，便于状态栏显示接近值（如 91%）
        good := 0
        for s in samples {
            off := (sy + s.dy) * stride + (sx + s.dx) * 4
            b := NumGet(scan0, off, "uchar")
            g := NumGet(scan0, off + 1, "uchar")
            r := NumGet(scan0, off + 2, "uchar")
            if Abs(r - s.r) <= var && Abs(g - s.g) <= var && Abs(b - s.b) <= var
                good += 1
        }
        return good / sampleCount
    }

    static Lock(pBmp, w, h) {
        rect := Buffer(16, 0)
        NumPut("int", 0, "int", 0, "int", w, "int", h, rect)
        data := Buffer(A_PtrSize = 8 ? 32 : 24, 0)
        ; ImageLockModeRead=1, PixelFormat32bppARGB=0x26200A
        if DllCall("gdiplus\GdipBitmapLockBits", "ptr", pBmp, "ptr", rect, "uint", 1, "int", 0x26200A, "ptr", data)
            return 0
        return { buf: data, scan0: NumGet(data, 16, "ptr"), stride: NumGet(data, 8, "int") }
    }

    static Unlock(pBmp, bits) {
        if bits && bits.HasProp("buf")
            DllCall("gdiplus\GdipBitmapUnlockBits", "ptr", pBmp, "ptr", bits.buf)
    }

    static GetPixel(bits, x, y) {
        off := y * bits.stride + x * 4
        b := NumGet(bits.scan0, off, "uchar")
        g := NumGet(bits.scan0, off + 1, "uchar")
        r := NumGet(bits.scan0, off + 2, "uchar")
        return { r: r, g: g, b: b }
    }

    static IsMagenta(col) {
        return col.r >= 250 && col.g <= 5 && col.b >= 250
    }

    static Shutdown() {
        this.cache := Map()
    }
}
