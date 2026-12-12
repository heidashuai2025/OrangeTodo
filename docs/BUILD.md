# 构建说明

## 目录结构

```
OrangeTodo/
├─ index.html            # 网页本体，唯一需要编辑的源文件
├─ android/              # 安卓工程
│  ├─ build.ps1          # 一键打包脚本
│  ├─ AndroidManifest.xml
│  ├─ assets/index.html  # 打包时自动生成，不入库
│  ├─ src/com/orangetodo/app/MainActivity.java
│  └─ res/               # 应用名与图标
├─ docs/                 # 截图与本文件
└─ release/              # 构建产物
```

## 打包

改完 `index.html` 后，在 `android` 目录执行：

```powershell
pwsh -File build.ps1              # 版本号沿用 1.0
pwsh -File build.ps1 -Version 1.1 # 出新版本
```

脚本会自动：同步网页 → 编译资源 → 编译 Java → 转 dex → 对齐 → 签名 → 校验，
成品输出到 `release/orange-todo-vX.X.apk`。

首次运行时若本机没有工具链，会自动从清华 / 腾讯镜像下载 JDK 17、build-tools、
platform（约 300MB），解压进 `android/.toolchain/`，之后不再重复下载。

## 签名

升级必须用同一把密钥签名，否则手机只能卸载重装。因此密钥和口令都不进仓库：

- 密钥文件 `签名密钥-release.jks` 只保存在本机，已被 `.gitignore` 排除
- 口令不写在脚本里，用环境变量传入：

```powershell
$env:ORANGE_KS_PASS = "你的口令"   # 当前会话有效
pwsh -File build.ps1
```

或每次都带参数：`pwsh -File build.ps1 -StorePass "你的口令"`。

密钥不存在时脚本会用该口令新建一把，但**新建的密钥无法覆盖已发布的安装包**。

## 其他约定

- 版本号换算成 versionCode：`1.0 → 10`、`1.1 → 11`，保证新版能覆盖旧版
- 应用不申请网络权限，页面全部内置在 `assets`，完全离线可用
- 待办数据存在 WebView 的本地存储中，卸载即清空
