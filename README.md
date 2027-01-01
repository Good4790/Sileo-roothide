# 飘散的烟定制版（RootHide / dpkg-arm64e）

本仓库是 Sileo 2.5.1 的 RootHide 定制版，固定版本号 `2.5.1-20`、包名 `org.coolstar.sileo_2.5.1-20_iphoneos-arm64e`。
变更与根因记录见 [docs/CHANGELOG.md](docs/CHANGELOG.md)，旧版 deb 存 `archive/deb/`（不入库）。

## 四个增强功能（原生合并，设置页开关）

| 功能 | 源码 | 说明 |
|------|------|------|
| 汉化补漏 | `Sileo/SileoEnhance/RoothideLogEnhancer.swift` | 补 `Sileo_Zh` 未覆盖的文案 |
| 黄字拦截 | 同上 | 拦截 Sileo 的黄色告警行 |
| dpkg-fill | `Sileo/SileoEnhance/DpkgFieldFixer.swift` | apt 完成后自动补 `status` 缺字段，缺才补、无缺跳过 |
| 架构竖条 | `Sileo/SileoEnhance/ArchIndicator.swift` | 包 cell 左侧显示架构色条，按架构缓存不重复上色 |

## 构建

```bash
# 需要 macOS（Xcode 15+）+ ldid + dpkg + xz + zstd
./build_roothide.sh          # 产出 org.coolstar.sileo_2.5.1-20_iphoneos-arm64e.deb
```

CI 走 `.github/workflows/roothide-arm64e.yml`，`runner` 可选 `macos-14` / `macos-13` / `macos-15`（默认 `macos-15` 排队久，一般派 `macos-14`）。

# Sileo
[![Build](https://github.com/Sileo/Sileo/actions/workflows/main.yml/badge.svg)](https://github.com/Sileo/Sileo/actions/workflows/main.yml)

A modern APT package manager frontend

# Info

Sileo focuses on speed, features, and a modern feel. It is made with love by people from all over the world!

Our official Twitter is [@GetSileo](https://twitter.com/getsileo).

# Support

For support, ask in the [Sileo Discord server](https://discord.com/invite/Udn4kQg) or contact [@SileoSupport on Twitter](https://twitter.com/sileosupport).

# Support the project 

If you would like to help support the development of Sileo, consider donating at the following links:

* Amy (Sileo Developer): [Patreon](https://www.patreon.com/elihwyma), [Paypal](https://paypal.me/anamy1024)
* Aarnav (Canister Developer/Maintainer): [Github Sponsors](https://github.com/sponsors/tale), [Patreon](https://www.patreon.com/aarnavtale), [Paypal](https://paypal.me/aatale)

# Contribute

For localization, [join our Crowdin project](https://crowdin.com/project/sileo) and submit your translations there.

For software, make a Pull Request with your changes and our team will review it.

1. Clone this repository
    ```sh
    git clone --recursive https://github.com/Sileo/Sileo
    ```
2. Set the `DEVELOPMENT_TEAM` Build Setting
    
    There are multiple ways to do this, for example:
    
    * Using Xcode Custom Paths
        * Go to Xcode > Preferences > Locations > Custom Paths
        * Add an entry with `Name` as `DEVELOPMENT_TEAM`, `Display Name` as `Development Team`, and `Path` as your Apple Developer Team ID
    * Using Xcode Build Settings
        * Set the `Development Team` Build Setting
        * Remember to never commit this change
        
3. Apply our git hooks by running: `git config core.hooksPath .githooks`
4. Open `Sileo.xcodeproj` and have at it!

If you have questions, ask in the Sileo Discord server.

#

Sileo Team 2018 - 2023
