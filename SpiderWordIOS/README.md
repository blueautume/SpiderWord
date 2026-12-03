# 词网 iOS

用 Xcode 打开 `WordWeb.xcodeproj`，选择 `WordWeb` 和一台 iPad 模拟器后运行。支持 iPadOS 17、iOS 17 及以上版本。真机签名可在 **Signing & Capabilities** 中设置。

界面、词网遍历、词链回顾和测验均用 Swift 实现。iOS 版的六份词库数据保存在本工程的 `WordDataSources/` 目录。Xcode 构建时将其转换为本地 JSON，并随应用打包数据来源说明。App 可离线使用，朗读使用设备上的英语语音。iPad 支持触控、外接键盘和标准游戏手柄。

使用相同的 App 标识符覆盖安装时，原 iOS 版本的词链进度、中文开关、主题和语速会沿用。
