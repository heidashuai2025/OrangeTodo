# 橙子待办

一个不联网、不注册、打开就能用的待办清单。网页端是单个 HTML 文件，安卓端是把同一个页面装进 WebView 的安装包。

| 浅色 | 深色 |
| :---: | :---: |
| <img src="docs/preview-light.png" width="330" alt="浅色模式"> | <img src="docs/preview-dark.png" width="330" alt="夜间模式"> |

## 功能

- 添加、勾选完成、双击改字、悬停删除
- 三档筛选：全部 / 未完成 / 已完成，另有一键清除已完成
- 顶部进度条实时反映完成比例
- 夜间模式开关，选择会被记住；没选过时跟随系统深浅色
- 数据存在本机 localStorage，刷新、关机都不丢

## 快速开始

**网页端**

打开 `index.html` 即可，也可直接丢进任意静态托管。因为文件名是 `index.html`，开启 GitHub Pages 后无需任何配置就能访问。

**安卓端**

下载 [release/orange-todo-v1.0.apk](release/orange-todo-v1.0.apk) 传到手机安装，首次安装需允许「安装未知来源应用」。支持 Android 5.0 及以上，安装包约 33 KB。

## 技术说明

纯原生实现，没有框架、构建工具和外部资源：

- 样式用 CSS 变量组织主题，切换夜间模式只是换一组变量
- 装饰性插画（整果、切面、图标）全部是手写内联 SVG，断网也不会裂图
- 状态是一个普通对象，改动后整体重渲染，配合 `localStorage` 持久化

安卓端的关键点在于加载方式：页面没有用 `file:///android_asset` 直读，而是拦截伪造的 `https://appassets.local/` 请求并从 assets 返回内容。这样页面处于正常的"安全源"，WebView 的 localStorage 才能稳定写入。应用不申请任何权限，包括网络权限。

## 目录结构

```
OrangeTodo/
├─ index.html            # 网页本体，也是 App 的页面源
├─ android/              # 安卓工程
│  ├─ build.ps1          # 一键打包脚本
│  ├─ assets/index.html  # 打包时自动同步
│  └─ src/…/MainActivity.java
├─ docs/
│  ├─ BUILD.md           # 构建与签名说明
│  └─ preview-*.png      # 截图
├─ release/              # 打包产物
└─ README.md
```

## 构建

```powershell
cd android
pwsh -File build.ps1              # 版本号沿用 1.0
pwsh -File build.ps1 -Version 1.1 # 出新版本
```

脚本会自动同步网页、编译资源与 Java、转 dex、对齐签名，产物输出到 `release/`。首次运行若本机没有工具链，会从国内镜像下载 JDK 17 与 Android SDK（约 300 MB），之后复用。密钥与口令的处理见 [docs/BUILD.md](docs/BUILD.md)。

## 说明

- 待办只保存在本机，卸载应用或清除站点数据会清空，没有云端备份
- 安卓端是 WebView 壳而非原生界面，暂时没有提醒通知
- 签名密钥不随仓库分发；升级必须用同一把密钥，否则只能卸载重装

## License

[MIT](LICENSE)
