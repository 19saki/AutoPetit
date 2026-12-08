#Requires AutoHotkey v2.0

; 可点击穿透的分层虚线框；可创建多个实例（金色识别框 / 蓝色吃饭框）。
class DashedOverlay {
    gui := 0
    hwnd := 0
    hdc := 0
    hbm := 0
    obm := 0
    lastX := -99999
    lastY := -99999
    lastW := 0
    lastH := 0
    shown := false
    colorB := 7
    colorG := 0xC1
    colorR := 0xFF

    __New(b := 7, g := 0xC1, r := 0xFF) {
        this.colorB := b
        this.colorG := g
        this.colorR := r
    }

    Show(x, y, w, h) {
        if w < 8 || h < 8 {
            this.Hide()
            return
        }
        if this.shown && this.hdc && x = this.lastX && y = this.lastY && w = this.lastW && h = this.lastH
            return
        this.EnsureGui()
        needRedraw := (w != this.lastW) || (h != this.lastH) || !this.hdc
        if needRedraw {
            if !this.Rebuild(w, h) {
                this.Hide()
                return
            }
            this.lastW := w
            this.lastH := h
        }
        if needRedraw || !this.shown || x != this.lastX || y != this.lastY {
            this.Present(x, y, w, h)
            this.lastX := x
            this.lastY := y
        }
        if !this.shown {
            this.gui.Show("NA")
            this.shown := true
            WinSetAlwaysOnTop(true, "ahk_id " this.hwnd)
        }
    }

    Hide() {
        if this.gui && this.shown {
            this.gui.Hide()
            this.shown := false
        }
    }

    Shutdown() {
        this.Hide()
        this.FreeBitmap()
        if this.gui {
            this.gui.Destroy()
            this.gui := 0
            this.hwnd := 0
        }
        this.lastW := 0
        this.lastH := 0
    }

    EnsureGui() {
        if this.gui
            return
        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x20 +E0x80000 +E0x08000000")
        g.Show("Hide")
        this.gui := g
        this.hwnd := g.Hwnd
    }

    Rebuild(w, h) {
        this.FreeBitmap()
        hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
        if !hdc
            return false
        bi := Buffer(40, 0)
        NumPut("uint", 40, "int", w, "int", -h, "ushort", 1, "ushort", 32, bi)
        hbm := DllCall("gdi32\CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
        if !hbm || !bits {
            DllCall("DeleteDC", "ptr", hdc)
            return false
        }
        stride := w * 4
        DllCall("RtlZeroMemory", "ptr", bits, "uptr", stride * h)
        this.DrawDashedRect(bits, stride, w, h)
        this.obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
        this.hdc := hdc
        this.hbm := hbm
        return true
    }

    DrawDashedRect(bits, stride, w, h) {
        b := this.colorB, g := this.colorG, r := this.colorR, a := 255
        thickness := 2
        dash := 10
        gap := 6
        cycle := dash + gap
        loop thickness {
            t := A_Index - 1
            x0 := t
            y0 := t
            x1 := w - 1 - t
            y1 := h - 1 - t
            if x1 <= x0 || y1 <= y0
                continue
            x := x0
            while x <= x1 {
                if Mod(x - x0, cycle) < dash {
                    this.PutPx(bits, stride, x, y0, w, h, b, g, r, a)
                    this.PutPx(bits, stride, x, y1, w, h, b, g, r, a)
                }
                x += 1
            }
            y := y0
            while y <= y1 {
                if Mod(y - y0, cycle) < dash {
                    this.PutPx(bits, stride, x0, y, w, h, b, g, r, a)
                    this.PutPx(bits, stride, x1, y, w, h, b, g, r, a)
                }
                y += 1
            }
        }
    }

    PutPx(bits, stride, x, y, w, h, b, g, r, a) {
        if x < 0 || y < 0 || x >= w || y >= h
            return
        off := y * stride + x * 4
        NumPut("uchar", b, bits, off)
        NumPut("uchar", g, bits, off + 1)
        NumPut("uchar", r, bits, off + 2)
        NumPut("uchar", a, bits, off + 3)
    }

    Present(x, y, w, h) {
        pt := Buffer(8, 0)
        NumPut("int", x, "int", y, pt)
        sz := Buffer(8, 0)
        NumPut("int", w, "int", h, sz)
        src := Buffer(8, 0)
        blend := Buffer(4, 0)
        NumPut("uchar", 0, "uchar", 0, "uchar", 255, "uchar", 1, blend)
        DllCall("UpdateLayeredWindow"
            , "ptr", this.hwnd
            , "ptr", 0
            , "ptr", pt
            , "ptr", sz
            , "ptr", this.hdc
            , "ptr", src
            , "uint", 0
            , "ptr", blend
            , "uint", 2)
    }

    FreeBitmap() {
        if this.hdc {
            if this.obm
                DllCall("SelectObject", "ptr", this.hdc, "ptr", this.obm, "ptr")
            if this.hbm
                DllCall("DeleteObject", "ptr", this.hbm)
            DllCall("DeleteDC", "ptr", this.hdc)
        }
        this.hdc := 0
        this.hbm := 0
        this.obm := 0
    }
}

; 绿色竿点圆 + 采样点（点击穿透；拖拽由 PreviewApp 按屏幕坐标判定）
class CircleOverlay {
    gui := 0
    hwnd := 0
    hdc := 0
    hbm := 0
    obm := 0
    lastX := -99999
    lastY := -99999
    lastW := 0
    lastH := 0
    lastSig := ""
    shown := false
    colorB := 0x20
    colorG := 0xC8
    colorR := 0x40
    pad := 12

    __New(b := 0x20, g := 0xC8, r := 0x40) {
        this.colorB := b
        this.colorG := g
        this.colorR := r
    }

    ; cx,cy,r：屏幕像素；pts：屏幕坐标采样点（可空）
    Show(cx, cy, r, pts := 0) {
        r := Integer(Round(Max(6, r)))
        pad := this.pad
        w := r * 2 + pad * 2
        h := w
        x := Integer(Round(cx - r - pad))
        y := Integer(Round(cy - r - pad))
        sig := r . "@" . Integer(Round(cx)) . "," . Integer(Round(cy)) . "|" . this.PtsSig(pts)
        if this.shown && this.hdc && sig = this.lastSig && x = this.lastX && y = this.lastY
            return
        this.EnsureGui()
        if !this.Rebuild(w, h, r, pad, cx, cy, x, y, pts) {
            this.Hide()
            return
        }
        this.Present(x, y, w, h)
        this.lastX := x, this.lastY := y, this.lastW := w, this.lastH := h
        this.lastSig := sig
        if !this.shown {
            this.gui.Show("NA")
            this.shown := true
            WinSetAlwaysOnTop(true, "ahk_id " this.hwnd)
        }
    }

    PtsSig(pts) {
        if !pts || !IsObject(pts) || !pts.HasProp("Length") || pts.Length < 1
            return ""
        s := ""
        for p in pts
            s .= Integer(p.x) . "," . Integer(p.y) . ";"
        return s
    }

    Hide() {
        if this.gui && this.shown {
            this.gui.Hide()
            this.shown := false
        }
    }

    Shutdown() {
        this.Hide()
        this.FreeBitmap()
        if this.gui {
            this.gui.Destroy()
            this.gui := 0
            this.hwnd := 0
        }
        this.lastW := 0
        this.lastH := 0
        this.lastSig := ""
    }

    EnsureGui() {
        if this.gui
            return
        g := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x20 +E0x80000 +E0x08000000")
        g.Show("Hide")
        this.gui := g
        this.hwnd := g.Hwnd
    }

    Rebuild(w, h, r, pad, screenCx, screenCy, winX, winY, pts) {
        this.FreeBitmap()
        hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
        if !hdc
            return false
        bi := Buffer(40, 0)
        NumPut("uint", 40, "int", w, "int", -h, "ushort", 1, "ushort", 32, bi)
        hbm := DllCall("gdi32\CreateDIBSection", "ptr", hdc, "ptr", bi, "uint", 0, "ptr*", &bits := 0, "ptr", 0, "uint", 0, "ptr")
        if !hbm || !bits {
            DllCall("DeleteDC", "ptr", hdc)
            return false
        }
        stride := w * 4
        DllCall("RtlZeroMemory", "ptr", bits, "uptr", stride * h)
        lcx := pad + r
        lcy := pad + r
        this.DrawDashedCircle(bits, stride, w, h, lcx, lcy, r)
        this.DrawCross(bits, stride, w, h, lcx, lcy, 7)
        if pts && IsObject(pts) && pts.HasProp("Length") {
            for p in pts {
                lx := Integer(Round(p.x - winX))
                ly := Integer(Round(p.y - winY))
                this.FillDot(bits, stride, w, h, lx, ly, 3)
            }
        }
        this.obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
        this.hdc := hdc
        this.hbm := hbm
        return true
    }

    DrawDashedCircle(bits, stride, w, h, cx, cy, radius) {
        b := this.colorB, g := this.colorG, rc := this.colorR, a := 255
        thickness := 2
        dash := 10
        gap := 6
        cycle := dash + gap
        steps := Max(96, Integer(Round(6.28318530718 * radius)))
        i := 0
        while i < steps {
            if Mod(i, cycle) < dash {
                ang := (i * 6.28318530718) / steps
                loop thickness {
                    rr := radius - (A_Index - 1)
                    if rr < 1
                        continue
                    x := Integer(Round(cx + Cos(ang) * rr))
                    y := Integer(Round(cy + Sin(ang) * rr))
                    this.PutPx(bits, stride, x, y, w, h, b, g, rc, a)
                }
            }
            i += 1
        }
    }

    DrawCross(bits, stride, w, h, cx, cy, arm) {
        b := this.colorB, g := this.colorG, rc := this.colorR, a := 255
        x := cx - arm
        while x <= cx + arm {
            this.PutPx(bits, stride, Integer(Round(x)), Integer(Round(cy)), w, h, b, g, rc, a)
            x += 1
        }
        y := cy - arm
        while y <= cy + arm {
            this.PutPx(bits, stride, Integer(Round(cx)), Integer(Round(y)), w, h, b, g, rc, a)
            y += 1
        }
    }

    FillDot(bits, stride, w, h, cx, cy, rad) {
        b := this.colorB, g := this.colorG, rc := this.colorR, a := 255
        yy := cy - rad
        while yy <= cy + rad {
            xx := cx - rad
            while xx <= cx + rad {
                if (xx - cx) * (xx - cx) + (yy - cy) * (yy - cy) <= rad * rad
                    this.PutPx(bits, stride, xx, yy, w, h, b, g, rc, a)
                xx += 1
            }
            yy += 1
        }
    }

    PutPx(bits, stride, x, y, w, h, b, g, r, a) {
        if x < 0 || y < 0 || x >= w || y >= h
            return
        off := y * stride + x * 4
        NumPut("uchar", b, bits, off)
        NumPut("uchar", g, bits, off + 1)
        NumPut("uchar", r, bits, off + 2)
        NumPut("uchar", a, bits, off + 3)
    }

    Present(x, y, w, h) {
        pt := Buffer(8, 0)
        NumPut("int", x, "int", y, pt)
        sz := Buffer(8, 0)
        NumPut("int", w, "int", h, sz)
        src := Buffer(8, 0)
        blend := Buffer(4, 0)
        NumPut("uchar", 0, "uchar", 0, "uchar", 255, "uchar", 1, blend)
        DllCall("UpdateLayeredWindow"
            , "ptr", this.hwnd
            , "ptr", 0
            , "ptr", pt
            , "ptr", sz
            , "ptr", this.hdc
            , "ptr", src
            , "uint", 0
            , "ptr", blend
            , "uint", 2)
    }

    FreeBitmap() {
        if this.hdc {
            if this.obm
                DllCall("SelectObject", "ptr", this.hdc, "ptr", this.obm, "ptr")
            if this.hbm
                DllCall("DeleteObject", "ptr", this.hbm)
            DllCall("DeleteDC", "ptr", this.hdc)
        }
        this.hdc := 0
        this.hbm := 0
        this.obm := 0
    }
}
