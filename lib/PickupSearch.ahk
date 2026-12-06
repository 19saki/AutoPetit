#Requires AutoHotkey v2.0

; 拾取提示：原图 pickup_prompt.png 原样匹配，不做任何处理。
; 固定客户区矩形 x=1258 y=652 w=148 h=28（用户高度 27，模板 28，底边 +1）。
class PickupSearch {
    static MinRatio := 0.70
    static ColorVar := 40
    static SampleStep := 1
    static ScanStep := 1
    static File := A_ScriptDir "\assets\pickup_prompt.png"
    static RelX := 1258
    static RelY := 652
    static RelW := 148
    static RelH := 28
    static cache := 0

    static GetSearchRect(info) {
        return {
            x: info.clientX + this.RelX,
            y: info.clientY + this.RelY,
            w: this.RelW,
            h: this.RelH
        }
    }

    static Warmup() {
        this.LoadTemplate()
    }

    static Scan(info) {
        result := { found: false, x: 0, y: 0, error: "", rect: 0, ms: 0, ratio: 0 }
        if !info.found
            return result
        rect := this.GetSearchRect(info)
        result.rect := rect
        start := A_TickCount
        tmpl := this.LoadTemplate()
        if tmpl.HasProp("error") {
            result.error := tmpl.error
            result.ms := A_TickCount - start
            return result
        }
        if rect.w < tmpl.w || rect.h < tmpl.h {
            result.error := "too_small"
            result.ms := A_TickCount - start
            return result
        }
        pBmp := ScreenCapture.CaptureRectBitmap(rect.x, rect.y, rect.w, rect.h)
        if !pBmp {
            result.ms := A_TickCount - start
            result.error := "capture"
            return result
        }
        try {
            found := this.FindInBitmap(pBmp, rect.x, rect.y)
            result.found := found.found
            result.x := found.x
            result.y := found.y
            result.error := found.error
            result.ratio := found.HasProp("ratio") ? found.ratio : 0
        } finally {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        result.ms := A_TickCount - start
        return result
    }

    static LoadTemplate() {
        if this.cache
            return this.cache
        path := this.File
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
            samples := []
            ty := 0
            while ty < h {
                tx := 0
                while tx < w {
                    col := this.GetPixel(bits, tx, ty)
                    samples.Push({ dx: tx, dy: ty, r: col.r, g: col.g, b: col.b })
                    tx += this.SampleStep
                }
                ty += this.SampleStep
            }
        } finally {
            this.Unlock(pBmp, bits)
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        if !samples.Length
            return { error: "empty" }
        this.cache := { w: w, h: h, samples: samples }
        return this.cache
    }

    static FindInBitmap(pBmp, originX, originY) {
        result := { found: false, x: 0, y: 0, error: "", ratio: 0 }
        tmpl := this.LoadTemplate()
        if tmpl.HasProp("error") {
            result.error := tmpl.error
            return result
        }
        DllCall("gdiplus\GdipGetImageWidth", "ptr", pBmp, "uint*", &sw := 0)
        DllCall("gdiplus\GdipGetImageHeight", "ptr", pBmp, "uint*", &sh := 0)
        if sw < tmpl.w || sh < tmpl.h
            return result
        bits := this.Lock(pBmp, sw, sh)
        if !bits {
            result.error := "lock"
            return result
        }
        try {
            scan0 := bits.scan0
            stride := bits.stride
            maxX := sw - tmpl.w
            maxY := sh - tmpl.h
            bestRatio := 0.0
            bestX := 0
            bestY := 0
            sy := 0
            while sy <= maxY {
                sx := 0
                while sx <= maxX {
                    ratio := this.SampleRatio(scan0, stride, sx, sy, tmpl.samples)
                    if ratio > bestRatio {
                        bestRatio := ratio
                        bestX := sx
                        bestY := sy
                    }
                    sx += this.ScanStep
                }
                sy += this.ScanStep
            }
            result.ratio := bestRatio
            if bestRatio >= this.MinRatio {
                result.found := true
                result.x := originX + bestX
                result.y := originY + bestY
            }
            return result
        } finally {
            this.Unlock(pBmp, bits)
        }
    }

    static SampleRatio(scan0, stride, sx, sy, samples) {
        good := 0
        sampleCount := samples.Length
        var := this.ColorVar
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

    static Shutdown() {
        this.cache := 0
    }
}
