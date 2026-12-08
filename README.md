# AutoPetit

《星布谷地》本地辅助小工具（Windows）。基于屏幕识别与模拟按键，**不修改游戏文件、不读写游戏内存、不做注入**。

## 开箱即用（推荐）

1. 从本仓库的 [Releases](../../releases) 下载 `AutoPetit-v1.1.1-win64.zip`
2. 解压到任意目录（路径不要含特殊权限问题）
3. 双击运行 `AutoPetit.exe`
4. 首次运行会在同目录生成 `config.ini`（可用 `config.example.ini` 对照默认项）

无需安装 AutoHotkey。可执行文件由官方 Ahk2Exe 将脚本与 AHK v2 解释器一并编译而成。

### 系统要求

- Windows 10 / 11（64 位）
- 建议游戏分辨率 **1920×1080 无边框**（识别模板按此校准）
- 需已安装 [Microsoft Edge WebView2 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)（多数 Win10/11 已自带）
- **无需安装 Python**：发布包内含 `vision/vision_worker.exe`（已内置 OpenCV 咬钩 / 捕虫 / 赶海 / 红线识别，无黑框控制台）

若启动提示缺少 WebView2，请安装官方 Evergreen Bootstrapper 后重试。

### 使用说明

- **小窗**：默认约 160×500，不可缩放；可拖动位置；可「收纳」到屏幕边缘成细条，再点开
- **总开关**：面板顶部开关，或热键 `Ctrl+Alt+S`
- **紧急退出**：`Ctrl+Alt+Q`（松开按键并退出）
- **托盘**：任务栏通常不显示窗口按钮；右键托盘图标可打开小窗 / 设置 / 收纳 / 退出
- **设置大窗**：点四角「打开设置」图标；可调整自动动作、识别阈值等

### 免责声明

本工具仅为本地辅助学习项目。使用自动化可能违反游戏用户协议或相关规定，请自行评估风险。作者不对封号、损失或合规问题负责。

## 从源码运行（开发者）

1. 安装 [AutoHotkey v2](https://www.autohotkey.com/)（64 位）
2. **优先**：构建内置视觉进程（用户无需 Python）  
   `powershell -ExecutionPolicy Bypass -File .\scripts\build_fishing_worker.ps1`  
   会生成 `vision/vision_worker.exe`
3. 若暂无 exe：安装 Python 3.10+，`pip install -r requirements.txt`，程序会回退用 `vision/fishing_worker.py`
4. 用 AHK 运行 `AutoPetit.ahk`
5. 依赖目录：`lib/`、`vision/`、`ui/`、`assets/fishing/`、`assets/exploration/`

## 一键发版

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\build_release.ps1
```

产出：`release/AutoPetit-v1.1.1-win64.zip`

## 自行编译 exe

本机需已安装 AHK v2 与 Ahk2Exe，在 PowerShell 中（路径按本机调整）：

```powershell
# 1) 先打视觉 worker（开箱即用关键）
powershell -ExecutionPolicy Bypass -File .\scripts\build_fishing_worker.ps1

# 2) 再编译主程序
& "C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe" `
  /in "D:\path\to\AutoPetit.ahk" `
  /out "D:\path\to\AutoPetit.exe" `
  /base "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
```

编译后的 `AutoPetit.exe` 仍需与同目录旁路文件一起分发：`ui/`、`assets/`（含 `assets/fishing/` 与 `assets/exploration/`）、`vision/vision_worker.exe`、`lib/WebView2/64bit/WebView2Loader.dll`（以及 32bit 若需要）、`config.example.ini`。不要把个人的 `config.ini` 或 `webview-data/` 打进发布包。

## 目录结构（发布 zip）

```
AutoPetit.exe
config.example.ini
README.md
LICENSE
THIRD_PARTY.md
ui/index.html
assets/*.png
assets/fishing/bite_icon.png
assets/fishing/tool_tab.png
assets/fishing/rod_action_icon.png
assets/exploration/bug_catch_icon.png
assets/exploration/tongs_catch_icon.png
vision/vision_worker.exe
lib/WebView2/64bit/WebView2Loader.dll
lib/WebView2/32bit/WebView2Loader.dll
captures/.gitkeep
```

## 许可证与致谢

- 本项目源码见仓库；**发行的 `AutoPetit.exe` 内含 AutoHotkey v2 解释器**，AutoHotkey 以 **GPLv2** 授权，因此分发 exe 时必须附带许可证文本（见 `LICENSE`），并提供获取本项目源码的方式（本仓库）。
- WebView2 AHK 包装、`Promise.ahk`、`ComVar.ahk` 来自 [thqby](https://github.com/thqby) 相关开源项目，详见 `THIRD_PARTY.md`。
- Microsoft WebView2 Loader DLL 遵循 Microsoft 相关许可，运行时由本机 Evergreen WebView2 提供。
- 捕虫/赶海 OpenCV 识别逻辑与模板参考 [MaaPetit](https://github.com/) 实现。

## 热键速查

| 热键 | 作用 |
|------|------|
| `Ctrl+Alt+S` | 切换总开关 |
| `Ctrl+Alt+Q` | 紧急停止并退出 |
| `Alt+1`～`Alt+5` | 游戏内切换：捕虫赶海 / 钓鱼 / 吃饭 / 拾取 / 过剧情 |
