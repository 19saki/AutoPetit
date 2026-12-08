#Requires AutoHotkey v2.0

class ScreenCapture {
    static token := 0
    static gdiplus := 0

    static Startup() {
        if this.token
            return true
        this.gdiplus := DllCall("LoadLibrary", "str", "gdiplus", "ptr")
        si := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        NumPut("uint", 1, si)
        if DllCall("gdiplus\GdiplusStartup", "ptr*", &token := 0, "ptr", si, "ptr", 0) {
            this.token := 0
            return false
        }
        this.token := token
        return true
    }

    static Shutdown() {
        if this.token {
            DllCall("gdiplus\GdiplusShutdown", "ptr", this.token)
            this.token := 0
        }
        if this.gdiplus {
            DllCall("FreeLibrary", "ptr", this.gdiplus)
            this.gdiplus := 0
        }
    }

    static CaptureRectBitmap(x, y, w, h) {
        if w <= 0 || h <= 0
            return 0
        if !this.Startup()
            return 0
        hdcScreen := DllCall("GetDC", "ptr", 0, "ptr")
        if !hdcScreen
            return 0
        hdcMem := DllCall("CreateCompatibleDC", "ptr", hdcScreen, "ptr")
        hbm := DllCall("CreateCompatibleBitmap", "ptr", hdcScreen, "int", w, "int", h, "ptr")
        old := DllCall("SelectObject", "ptr", hdcMem, "ptr", hbm, "ptr")
        ok := DllCall("BitBlt", "ptr", hdcMem, "int", 0, "int", 0, "int", w, "int", h
            , "ptr", hdcScreen, "int", x, "int", y, "uint", 0x00CC0020)
        DllCall("SelectObject", "ptr", hdcMem, "ptr", old, "ptr")
        DllCall("DeleteDC", "ptr", hdcMem)
        DllCall("ReleaseDC", "ptr", 0, "ptr", hdcScreen)
        if !ok {
            DllCall("DeleteObject", "ptr", hbm)
            return 0
        }
        if DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", hbm, "ptr", 0, "ptr*", &pBitmap := 0) || !pBitmap {
            DllCall("DeleteObject", "ptr", hbm)
            return 0
        }
        DllCall("DeleteObject", "ptr", hbm)
        return pBitmap
    }

    static CaptureClientBitmap(info) {
        if !info.found || info.clientW <= 0 || info.clientH <= 0
            return 0
        return this.CaptureRectBitmap(info.clientX, info.clientY, info.clientW, info.clientH)
    }

    ; format: "png" (default) or "bmp" — BMP is faster for vision IPC (no zlib).
    static SaveRect(x, y, w, h, path, format := "png") {
        pBitmap := this.CaptureRectBitmap(x, y, w, h)
        if !pBitmap
            return false
        clsid := Buffer(16, 0)
        enc := (StrLower(format) = "bmp")
            ? "{557CF400-1A04-11D3-9A73-0000F81EF32E}"
            : "{557CF406-1A04-11D3-9A73-0000F81EF32E}"
        if DllCall("ole32\CLSIDFromString", "wstr", enc, "ptr", clsid) {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBitmap)
            return false
        }
        status := DllCall("gdiplus\GdipSaveImageToFile", "ptr", pBitmap, "wstr", path, "ptr", clsid, "ptr", 0)
        DllCall("gdiplus\GdipDisposeImage", "ptr", pBitmap)
        return status = 0 && FileExist(path)
    }
}
