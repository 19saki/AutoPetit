#Requires AutoHotkey v2.0

; Bridge to vision/vision_worker.exe (bite + catch + red-line OpenCV).
; Uses CreateProcess + anonymous pipes + CREATE_NO_WINDOW (no black console).
class FishingVision {
    static pyExe := ""
    static workerExe := ""
    static workerScript := ""
    static useBundled := false
    static framePath := ""
    static tmpDir := ""
    static ready := false
    static lastError := ""
    static lastBiteNote := "—"
    static lastBitePct := 0
    static lastCatchNote := "—"
    static lastCatchPct := 0
    static lastMs := 0
    static biteReady := false
    static toolTabReady := false
    static rodActionReady := false
    static bugReady := false
    static tongsReady := false

    ; Pipe / process handles
    static hProcess := 0
    static hThread := 0
    static hStdInWr := 0
    static hStdOutRd := 0
    static readBuf := ""
    static pid := 0

    ; MaaPetit reel timings (seconds)
    static InitialLiftHoldS := 1.10
    static RedHoldS := 0.16
    static RedReleaseS := 0.045
    static RedClearConfirmFrames := 1
    static RedEntryMinHoldS := 0.08
    static RedEventDebounceS := 0.35
    static HdrHeartbeatHoldS := 0.48
    static HdrHeartbeatReleaseS := 0.045
    static ReelTimeoutS := 45.0
    static BitePollMs := 60

    static EnsureRuntimeDirs() {
        frames := A_ScriptDir "\runtime\frames"
        tmp := A_ScriptDir "\runtime\tmp"
        try DirCreate(frames)
        try DirCreate(tmp)
        this.tmpDir := tmp
        this.framePath := frames "\fish_frame.bmp"
        ; Drop stale empty PyInstaller extract dirs from prior crashes.
        try {
            loop files tmp "\_MEI*", "D" {
                try DirDelete(A_LoopFileFullPath, true)
            }
        } catch {
        }
    }

    static Warmup() {
        this.workerExe := ""
        preferred := A_ScriptDir "\vision\vision_worker.exe"
        legacy := A_ScriptDir "\vision\fishing_worker.exe"
        if FileExist(preferred)
            this.workerExe := preferred
        else if FileExist(legacy)
            this.workerExe := legacy
        this.workerScript := A_ScriptDir "\vision\fishing_worker.py"
        this.EnsureRuntimeDirs()
        this.useBundled := false
        this.pyExe := ""
        this.lastError := ""
        this.lastBiteNote := "待命"
        this.lastBitePct := 0
        this.lastCatchNote := "待命"
        this.lastCatchPct := 0
        ; 优先内置 exe（开箱即用，无需系统 Python / Conda）
        if this.workerExe != "" {
            this.useBundled := true
            return this.StartWorker()
        }
        if !FileExist(this.workerScript) {
            this.lastError := "缺少 vision/vision_worker.exe（或 .py）。请运行 scripts\build_fishing_worker.ps1 或 pip install -r requirements.txt"
            this.ready := false
            return false
        }
        if !this.EnsurePython() {
            this.ready := false
            return false
        }
        return this.StartWorker()
    }

    static Shutdown() {
        try this.Request({ cmd: "quit" }, 800)
        this.KillWorker()
        this.ready := false
        this.lastBiteNote := "—"
        this.lastBitePct := 0
        this.lastCatchNote := "—"
        this.lastCatchPct := 0
        try FileDelete(this.framePath)
    }

    static EnsurePython() {
        if this.pyExe != "" && FileExist(this.pyExe)
            return true
        candidates := []
        try {
            out := this.RunCapture("py -3 -c `"import sys;print(sys.executable)`"")
            if out != ""
                candidates.Push(Trim(out))
        } catch {
        }
        try {
            out := this.RunCapture("python -c `"import sys;print(sys.executable)`"")
            if out != ""
                candidates.Push(Trim(out))
        } catch {
        }
        for exe in candidates {
            if exe != "" && FileExist(exe) {
                chk := this.RunCapture('"' exe '" -c "import cv2,numpy;print(`"ok`")"')
                if InStr(chk, "ok") {
                    this.pyExe := exe
                    return true
                }
                this.lastError := "Python 缺 OpenCV，请 pip install -r requirements.txt"
            }
        }
        if this.lastError = ""
            this.lastError := "未找到 Python（需安装并 pip install -r requirements.txt）"
        return false
    }

    static RunCapture(cmd) {
        shell := ComObject("WScript.Shell")
        exec := shell.Exec(A_ComSpec " /C " cmd)
        deadline := A_TickCount + 20000
        while exec.Status = 0 && A_TickCount < deadline
            Sleep 30
        out := ""
        try out := exec.StdOut.ReadAll()
        catch {
        }
        return Trim(out, " `t`r`n")
    }

    static StartWorker() {
        this.KillWorker()
        try {
            this.EnsureRuntimeDirs()
            EnvSet("AUTOPETIT_ROOT", A_ScriptDir)
            ; PyInstaller onefile extracts under TEMP/TMP — keep _MEI* inside project runtime/.
            if this.tmpDir != "" {
                EnvSet("TEMP", this.tmpDir)
                EnvSet("TMP", this.tmpDir)
            }
            if this.useBundled
                cmdLine := '"' this.workerExe '"'
            else
                cmdLine := '"' this.pyExe '" "' this.workerScript '"'

            if !this.SpawnHidden(cmdLine) {
                this.lastError := this.lastError != "" ? this.lastError : "worker CreateProcess 失败"
                this.KillWorker()
                return false
            }

            line := this.ReadLine(this.useBundled ? 20000 : 8000)
            obj := this.ParseJson(line)
            if !IsObject(obj) || !this.JsonHas(obj, "ok") || !obj.ok {
                this.lastError := "worker 启动失败: " . line
                this.KillWorker()
                return false
            }
            this.biteReady := !!(this.JsonHas(obj, "bite_ready") && obj.bite_ready)
            this.toolTabReady := !!(this.JsonHas(obj, "tool_tab_ready") && obj.tool_tab_ready)
            this.rodActionReady := !!(this.JsonHas(obj, "rod_action_ready") && obj.rod_action_ready)
            this.bugReady := !!(this.JsonHas(obj, "bug_ready") && obj.bug_ready)
            this.tongsReady := !!(this.JsonHas(obj, "tongs_ready") && obj.tongs_ready)
            if !this.biteReady {
                this.lastError := "bite_icon 模板未加载"
                this.KillWorker()
                return false
            }
            this.ready := true
            this.lastError := ""
            this.lastBiteNote := "worker 就绪"
            this.lastCatchNote := (this.bugReady || this.tongsReady) ? "catch 就绪" : "catch 模板缺失"
            return true
        } catch as e {
            this.lastError := "worker 异常: " . e.Message
            this.KillWorker()
            return false
        }
    }

    ; CreateProcessW + anonymous pipes + CREATE_NO_WINDOW (0x08000000)
    static SpawnHidden(cmdLine) {
        this.hProcess := 0
        this.hThread := 0
        this.hStdInWr := 0
        this.hStdOutRd := 0
        this.readBuf := ""
        this.pid := 0

        saSize := A_PtrSize = 8 ? 24 : 12
        sa := Buffer(saSize, 0)
        NumPut("uint", saSize, sa, 0)
        NumPut("ptr", 0, sa, A_PtrSize = 8 ? 8 : 4)
        NumPut("int", 1, sa, A_PtrSize = 8 ? 16 : 8)  ; bInheritHandle

        hOutRd := 0, hOutWr := 0, hInRd := 0, hInWr := 0
        if !DllCall("CreatePipe", "ptr*", &hOutRd, "ptr*", &hOutWr, "ptr", sa, "uint", 0)
            return false
        ; Parent read end must NOT be inherited
        if !DllCall("SetHandleInformation", "ptr", hOutRd, "uint", 1, "uint", 0) {
            DllCall("CloseHandle", "ptr", hOutRd), DllCall("CloseHandle", "ptr", hOutWr)
            return false
        }
        if !DllCall("CreatePipe", "ptr*", &hInRd, "ptr*", &hInWr, "ptr", sa, "uint", 0) {
            DllCall("CloseHandle", "ptr", hOutRd), DllCall("CloseHandle", "ptr", hOutWr)
            return false
        }
        ; Parent write end must NOT be inherited
        if !DllCall("SetHandleInformation", "ptr", hInWr, "uint", 1, "uint", 0) {
            DllCall("CloseHandle", "ptr", hOutRd), DllCall("CloseHandle", "ptr", hOutWr)
            DllCall("CloseHandle", "ptr", hInRd), DllCall("CloseHandle", "ptr", hInWr)
            return false
        }

        ; STARTUPINFOW
        siSize := A_PtrSize = 8 ? 104 : 68
        si := Buffer(siSize, 0)
        NumPut("uint", siSize, si, 0)
        ; dwFlags = STARTF_USESTDHANDLES (0x100)
        NumPut("uint", 0x100, si, A_PtrSize = 8 ? 60 : 44)
        ; hStdInput / hStdOutput / hStdError
        offIn := A_PtrSize = 8 ? 80 : 56
        NumPut("ptr", hInRd, si, offIn)
        NumPut("ptr", hOutWr, si, offIn + A_PtrSize)
        NumPut("ptr", hOutWr, si, offIn + A_PtrSize * 2)

        pi := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
        CREATE_NO_WINDOW := 0x08000000
        cmdBuf := Buffer(StrPut(cmdLine, "UTF-16"))
        StrPut(cmdLine, cmdBuf, "UTF-16")

        ok := DllCall(
            "CreateProcessW",
            "ptr", 0,
            "ptr", cmdBuf,
            "ptr", 0,
            "ptr", 0,
            "int", 1,
            "uint", CREATE_NO_WINDOW,
            "ptr", 0,
            "ptr", 0,
            "ptr", si,
            "ptr", pi,
            "int"
        )

        ; Close child-inherited ends in parent
        DllCall("CloseHandle", "ptr", hOutWr)
        DllCall("CloseHandle", "ptr", hInRd)

        if !ok {
            DllCall("CloseHandle", "ptr", hOutRd)
            DllCall("CloseHandle", "ptr", hInWr)
            this.lastError := "CreateProcess 失败 (" A_LastError ")"
            return false
        }

        this.hProcess := NumGet(pi, 0, "ptr")
        this.hThread := NumGet(pi, A_PtrSize, "ptr")
        this.pid := NumGet(pi, A_PtrSize * 2, "uint")
        this.hStdOutRd := hOutRd
        this.hStdInWr := hInWr
        return true
    }

    static KillWorker() {
        if this.hStdInWr {
            try DllCall("CloseHandle", "ptr", this.hStdInWr)
            this.hStdInWr := 0
        }
        if this.hStdOutRd {
            try DllCall("CloseHandle", "ptr", this.hStdOutRd)
            this.hStdOutRd := 0
        }
        if this.hProcess {
            exitCode := 0
            if DllCall("GetExitCodeProcess", "ptr", this.hProcess, "uint*", &exitCode) && exitCode = 259 { ; STILL_ACTIVE
                DllCall("TerminateProcess", "ptr", this.hProcess, "uint", 1)
            }
            try DllCall("CloseHandle", "ptr", this.hProcess)
            this.hProcess := 0
        }
        if this.hThread {
            try DllCall("CloseHandle", "ptr", this.hThread)
            this.hThread := 0
        }
        this.pid := 0
        this.readBuf := ""
        this.ready := false
    }

    static WorkerAlive() {
        if !this.hProcess
            return false
        exitCode := 0
        if !DllCall("GetExitCodeProcess", "ptr", this.hProcess, "uint*", &exitCode)
            return false
        return exitCode = 259  ; STILL_ACTIVE
    }

    static EnsureWorker() {
        if this.ready && this.WorkerAlive()
            return true
        return this.StartWorker()
    }

    static ReadLine(timeoutMs := 3000) {
        if !this.hStdOutRd
            return ""
        deadline := A_TickCount + timeoutMs
        while A_TickCount < deadline {
            nl := InStr(this.readBuf, "`n")
            if nl {
                line := SubStr(this.readBuf, 1, nl - 1)
                this.readBuf := SubStr(this.readBuf, nl + 1)
                return Trim(line, "`r")
            }
            avail := 0
            if !DllCall("PeekNamedPipe", "ptr", this.hStdOutRd, "ptr", 0, "uint", 0, "ptr", 0, "uint*", &avail, "ptr", 0) {
                if !this.WorkerAlive()
                    break
            }
            if avail > 0 {
                chunk := Min(avail, 65536)
                buf := Buffer(chunk)
                read := 0
                if DllCall("ReadFile", "ptr", this.hStdOutRd, "ptr", buf, "uint", chunk, "uint*", &read, "ptr", 0) && read > 0 {
                    this.readBuf .= StrGet(buf, read, "UTF-8")
                    continue
                }
            }
            if !this.WorkerAlive() && avail = 0
                break
            Sleep 5
        }
        ; Timeout: return whatever we have without newline (best effort)
        if this.readBuf != "" {
            line := this.readBuf
            this.readBuf := ""
            return Trim(line, "`r`n")
        }
        return ""
    }

    static WriteLine(text) {
        if !this.hStdInWr
            return false
        data := text . "`n"
        ; UTF-8 bytes
        size := StrPut(data, "UTF-8") - 1
        buf := Buffer(size)
        StrPut(data, buf, "UTF-8")
        written := 0
        return !!DllCall("WriteFile", "ptr", this.hStdInWr, "ptr", buf, "uint", size, "uint*", &written, "ptr", 0)
    }

    static Request(obj, timeoutMs := 3000) {
        if !this.EnsureWorker()
            return { ok: false, error: this.lastError }
        try {
            line := this.ToJson(obj)
            if !this.WriteLine(line) {
                this.lastError := "worker 写入失败"
                this.ready := false
                return { ok: false, error: this.lastError }
            }
            respLine := this.ReadLine(timeoutMs)
            if respLine = "" {
                this.lastError := "worker 无响应"
                this.ready := false
                return { ok: false, error: this.lastError }
            }
            resp := this.ParseJson(respLine)
            if !IsObject(resp) {
                this.lastError := "JSON 解析失败: " . respLine
                return { ok: false, error: this.lastError }
            }
            if this.JsonHas(resp, "ms")
                this.lastMs := resp.ms
            return resp
        } catch as e {
            this.lastError := e.Message
            this.ready := false
            return { ok: false, error: this.lastError }
        }
    }

    static CaptureClientPng(info) {
        if !info || !info.found
            return false
        try FileDelete(this.framePath)
        return ScreenCapture.SaveRect(info.clientX, info.clientY, info.clientW, info.clientH, this.framePath, "bmp")
    }

    ; 加高内容框 GetFishSearchRect → 1280x720（钓 / 虫 / 海共用）
    static ContentSearchRoiNorm(info) {
        if !info || !info.found || info.clientW < 1 || info.clientH < 1
            return 0
        rect := IconSearch.GetFishSearchRect(info)
        sx := 1280.0 / info.clientW
        sy := 720.0 / info.clientH
        x := Integer(Round((rect.x - info.clientX) * sx))
        y := Integer(Round((rect.y - info.clientY) * sy))
        w := Integer(Round(rect.w * sx))
        h := Integer(Round(rect.h * sy))
        if x < 0
            x := 0
        if y < 0
            y := 0
        if x + w > 1280
            w := 1280 - x
        if y + h > 720
            h := 720 - y
        if w < 32 || h < 32
            return 0
        return [x, y, w, h]
    }

    static ApplyBiteFromScan(biteObj) {
        if !IsObject(biteObj)
            biteObj := { hit: false }
        if this.JsonHas(biteObj, "hit") && biteObj.hit {
            cc := this.JsonHas(biteObj, "cc") ? biteObj.cc : 0
            scale := this.JsonHas(biteObj, "scale") ? biteObj.scale : 1
            this.lastBitePct := Integer(Round(Min(100, cc * 100)))
            this.lastBiteNote := Format("咬钩 cc={1:.2f} s={2:.2f} {3:.2f}ms", cc, scale, this.lastMs)
            return { hit: true, note: this.lastBiteNote, pct: this.lastBitePct, cc: cc, scale: scale }
        }
        this.lastBitePct := 0
        this.lastBiteNote := Format("监视中 {1:.2f}ms", this.lastMs)
        return { hit: false, note: this.lastBiteNote, pct: 0 }
    }

    static ApplyCatchFromScan(resp) {
        bug := !!(this.JsonHas(resp, "bug") && resp.bug)
        tongs := !!(this.JsonHas(resp, "tongs") && resp.tongs)
        bugScore := this.JsonHas(resp, "bug_score") ? Number(resp.bug_score) : 0.0
        tongsScore := this.JsonHas(resp, "tongs_score") ? Number(resp.tongs_score) : 0.0
        best := Max(bugScore, tongsScore)
        this.lastCatchPct := Integer(Round(Min(100, best * 100)))
        if bug || tongs {
            which := bug && tongs ? "捕虫+赶海" : (bug ? "捕虫" : "赶海")
            this.lastCatchNote := Format("{1} sc={2:.2f} {3:.2f}ms", which, best, this.lastMs)
            return {
                hit: true, bug: bug, tongs: tongs,
                note: this.lastCatchNote, pct: this.lastCatchPct,
                bugScore: bugScore, tongsScore: tongsScore
            }
        }
        this.lastCatchPct := 0
        this.lastCatchNote := Format("监视中 {1:.2f}ms", this.lastMs)
        return { hit: false, bug: false, tongs: false, note: this.lastCatchNote, pct: 0, bugScore: bugScore, tongsScore: tongsScore }
    }

    ; 单帧合扫：Tab 早退 + detect_bite；捕虫/赶海共用加高识别框。
    static DetectScan(info, wantFish := true, wantCatch := false) {
        emptyBite := { hit: false, note: this.lastBiteNote, pct: this.lastBitePct }
        emptyCatch := { hit: false, bug: false, tongs: false, note: this.lastCatchNote, pct: this.lastCatchPct, bugScore: 0, tongsScore: 0 }
        if !this.CaptureClientPng(info) {
            this.lastBiteNote := "截图失败"
            this.lastBitePct := 0
            this.lastCatchNote := "截图失败"
            this.lastCatchPct := 0
            return {
                bite: { hit: false, note: this.lastBiteNote, pct: 0, error: true },
                catch: { hit: false, bug: false, tongs: false, note: this.lastCatchNote, pct: 0, bugScore: 0, tongsScore: 0, error: true }
            }
        }
        req := { cmd: "scan", path: this.framePath, fish: wantFish ? true : false, catch: wantCatch ? true : false, assist: false }
        roi := this.ContentSearchRoiNorm(info)
        if roi
            req.search_roi := roi
        resp := this.Request(req, 4000)
        if !this.JsonHas(resp, "ok") || !resp.ok {
            err := this.JsonHas(resp, "error") ? resp.error : "scan 失败"
            this.lastBiteNote := err
            this.lastCatchNote := err
            return {
                bite: { hit: false, note: err, pct: 0, error: true },
                catch: { hit: false, bug: false, tongs: false, note: err, pct: 0, bugScore: 0, tongsScore: 0, error: true }
            }
        }
        bite := wantFish ? this.ApplyBiteFromScan(this.JsonHas(resp, "bite") ? resp.bite : 0) : emptyBite
        catchHit := wantCatch ? this.ApplyCatchFromScan(resp) : emptyCatch
        return { bite: bite, catch: catchHit, resp: resp }
    }

    static DetectBite(info, assist := false) {
        pack := this.DetectScan(info, true, false)
        return pack.bite
    }

    static DetectCatch(info) {
        pack := this.DetectScan(info, false, true)
        return pack.catch
    }

    static ResetReel() {
        return this.Request({ cmd: "reset_reel" }, 2000)
    }

    static SampleBgRed(info) {
        if !this.CaptureClientPng(info)
            return { ok: false }
        return this.Request({ cmd: "sample_bg_red", path: this.framePath }, 4000)
    }

    static ObserveReel(info) {
        if !this.CaptureClientPng(info)
            return { ok: false, red: false, idle: false, error: "截图失败" }
        return this.Request({ cmd: "observe", path: this.framePath, use_lock: true }, 4000)
    }

    ; 仅查右下角 idle HUD（Tab / 工具可见），供 1.0.3 色块拉线结束判定
    static CheckIdle(info) {
        if !this.ready
            return false
        if !this.CaptureClientPng(info)
            return false
        resp := this.Request({ cmd: "hud", path: this.framePath }, 3000)
        if !IsObject(resp) || !this.JsonHas(resp, "ok") || !resp.ok
            return false
        return !!(this.JsonHas(resp, "idle") && resp.idle)
    }

    static StatusPack() {
        if !this.ready
            return { text: (this.lastError != "" ? this.lastError : "未就绪"), tone: "warn", pct: 0 }
        if this.lastBitePct > 0
            return { text: this.lastBiteNote, tone: "good", pct: this.lastBitePct }
        return { text: this.lastBiteNote, tone: "mute", pct: 0 }
    }

    static JsonHas(obj, key) {
        if !IsObject(obj)
            return false
        try {
            if obj.HasProp(key)
                return true
        } catch {
        }
        try {
            _ := obj.%key%
            return true
        } catch {
            return false
        }
    }

    ; ---- JSON encode (flat objects) ----
    static ToJson(obj) {
        if !(obj is Object)
            return this.ToJsonValue(obj)
        parts := []
        for k, v in obj.OwnProps() {
            parts.Push('"' k '":' this.ToJsonValue(v))
        }
        return "{" . this.Join(parts, ",") . "}"
    }

    static Join(arr, sep) {
        out := ""
        for i, v in arr {
            if i > 1
                out .= sep
            out .= v
        }
        return out
    }

    static ToJsonValue(v) {
        if v is String {
            s := StrReplace(v, "\", "\\")
            s := StrReplace(s, '"', '\"')
            return '"' s '"'
        }
        if v is Number
            return v is Integer ? String(v) : Format("{:.6g}", v)
        if v = true
            return "true"
        if v = false
            return "false"
        if v is Array {
            parts := []
            for item in v
                parts.Push(this.ToJsonValue(item))
            return "[" . this.Join(parts, ",") . "]"
        }
        if v is Object
            return this.ToJson(v)
        return "null"
    }

    ; Prefer MSHTML JSON.parse (validate), then materialize via FishingJson into AHK objects.
    static ParseJson(text) {
        text := Trim(text)
        if text = ""
            return 0
        try {
            static win := 0
            if !win {
                doc := ComObject("HTMLFile")
                doc.write("<meta http-equiv='X-UA-Compatible' content='IE=Edge'>")
                win := doc.parentWindow
            }
            win.JSON.parse(text)
            return FishingJson.Parse(text)
        } catch {
            return FishingJson.Parse(text)
        }
    }
}

; Tiny JSON parser for worker replies (objects/arrays/numbers/strings/bool/null).
class FishingJson {
    static i := 1
    static s := ""

    static Parse(text) {
        this.s := text
        this.i := 1
        try
            return this.Value()
        catch
            return 0
    }

    static Peek() {
        while this.i <= StrLen(this.s) {
            c := SubStr(this.s, this.i, 1)
            if c = " " || c = "`t" || c = "`r" || c = "`n"
                this.i += 1
            else
                return c
        }
        return ""
    }

    static Value() {
        c := this.Peek()
        if c = "{"
            return this.Object()
        if c = "["
            return this.Array()
        if c = '"'
            return this.ParseString()
        if c = "t" {
            this.Expect("true")
            return true
        }
        if c = "f" {
            this.Expect("false")
            return false
        }
        if c = "n" {
            this.Expect("null")
            return 0
        }
        return this.ParseNumber()
    }

    static Object() {
        this.Expect("{")
        obj := {}
        if this.Peek() = "}" {
            this.i += 1
            return obj
        }
        loop {
            key := this.ParseString()
            this.Expect(":")
            obj.%key% := this.Value()
            c := this.Peek()
            if c = "," {
                this.i += 1
                continue
            }
            this.Expect("}")
            return obj
        }
    }

    static Array() {
        this.Expect("[")
        arr := []
        if this.Peek() = "]" {
            this.i += 1
            return arr
        }
        loop {
            arr.Push(this.Value())
            c := this.Peek()
            if c = "," {
                this.i += 1
                continue
            }
            this.Expect("]")
            return arr
        }
    }

    static ParseString() {
        this.Expect('"')
        out := ""
        while this.i <= StrLen(this.s) {
            c := SubStr(this.s, this.i, 1)
            this.i += 1
            if c = '"'
                return out
            if c = "\" {
                n := SubStr(this.s, this.i, 1)
                this.i += 1
                if n = "n"
                    out .= "`n"
                else if n = "r"
                    out .= "`r"
                else if n = "t"
                    out .= "`t"
                else
                    out .= n
            } else
                out .= c
        }
        throw Error("unterminated string")
    }

    static ParseNumber() {
        start := this.i
        if SubStr(this.s, this.i, 1) = "-"
            this.i += 1
        while this.i <= StrLen(this.s) {
            c := SubStr(this.s, this.i, 1)
            if IsDigit(c) || c = "." || c = "e" || c = "E" || c = "+" || c = "-"
                this.i += 1
            else
                break
        }
        raw := SubStr(this.s, start, this.i - start)
        if raw = "" || raw = "-"
            throw Error("bad number")
        if InStr(raw, ".") || InStr(raw, "e") || InStr(raw, "E")
            return Number(raw)
        return Integer(raw)
    }

    static Expect(tok) {
        this.Peek()
        got := SubStr(this.s, this.i, StrLen(tok))
        if got != tok
            throw Error("expected " tok)
        this.i += StrLen(tok)
    }
}
