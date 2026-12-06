# 第三方组件说明

## AutoHotkey v2

- 网站: https://www.autohotkey.com/
- 许可证: GNU GPLv2
- 用途: 发布包中的 `AutoPetit.exe` 由 Ahk2Exe 将本项目脚本与 AutoHotkey64 基座编译而成。

## thqby / ahk2_lib（WebView2、Promise、ComVar）

- 作者: thqby
- 参考: https://github.com/thqby/ahk2_lib
- 文件: `lib/WebView2/WebView2.ahk`, `lib/Promise.ahk`, `lib/ComVar.ahk`
- 用途: 在 AHK v2 中嵌入 Microsoft Edge WebView2 控件并处理异步 Promise。
- 许可证: 请以上游仓库声明为准；使用时保留作者声明与版权信息。

## Microsoft WebView2

- Loader: `lib/WebView2/64bit/WebView2Loader.dll`, `lib/WebView2/32bit/WebView2Loader.dll`（来自 Microsoft.Web.WebView2 NuGet 包配套文件）
- 运行时: 本机安装的 WebView2 Evergreen Runtime（不随本 zip 分发完整 Fixed Version 运行时）
- 文档: https://developer.microsoft.com/microsoft-edge/webview2/
