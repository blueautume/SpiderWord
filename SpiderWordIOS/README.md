# 蜘蛛单词（SpiderWord）

用 Xcode 打开 `WordWeb.xcodeproj`，选择 `WordWeb` 和一台 iPad 模拟器后运行。支持 iPadOS 17、iOS 17 及以上版本。真机签名可在 **Signing & Capabilities** 中设置。

界面、词网遍历、词链回顾和测验均用 Swift 实现。iOS 版的六份词库数据保存在本工程的 `WordDataSources/` 目录。Xcode 构建时将其转换为本地 JSON，并随应用打包数据来源说明。iPhone 和 iPad 均支持实体手柄，也可以直接点屏幕上的对应按键。

单词与例句在设备上使用 Kokoro-82M v1.0 和美式英语 `af_heart` 音色合成。模型、发音索引和 ONNX Runtime 随应用提供，首次使用也可离线朗读。语速可在播放中调整。合成或播放失败时会尝试系统英语语音。更新词库时同步再生成发音索引，步骤见[离线朗读资源说明](scripts/Kokoro-resources.md)。

探索和详情的操作键在顶部，词链回顾和测验的操作键在面板底部。探索时左摇杆选词、A 确认、右摇杆直达，RT 朗读选中的词。长按 LT 约 0.65 秒可标记或取消标记，点击屏幕的「标记」按钮立即生效。交卷后可在题目和候选词之间移动，查详情或朗读，再返回原位置。

使用相同的 App 标识符覆盖安装时，原 iOS 版本的词链进度、中文开关、主题和语速会沿用。

## 词汇量测试与历史趋势

iPhone、iPad 和 Mac 在词网顶部选择「词汇量测试」（窄屏为柱状图图标），或按 V、长按手柄菜单键。测试期间保留原有词链。点选认识的词，再点一次可取消，未选的词按不认识计算。第一轮从 7 个词频档各抽 7 个词，第二轮抽 98 个新词，重点抽取第一轮认识率接近一半的词频档。结果基于第二轮各档认识比例，估算 7,000 个代表词中的认识量。

方向键或左摇杆选词，A 切换认识状态，B 回到上一个词。键盘 Q / E 或手柄 LB / RB 分别表示不认识 / 认识并前进。点「进入第二轮」「查看结果」或长按 Y 继续。结果页按认识和不认识分组，可切换中文、查看详情、朗读或标记。

点「历史趋势」或按 H 可查看这台设备上完成的测试，选择日期查看各档成绩。返回测试可继续作答。退出测试会返回原词网，未交卷的作答不会写入历史。网页版、iOS 和 Mac 版各自在本地保存记录。

## macOS

在 Xcode 中选择 `SpiderWordMac` 和 **My Mac** 后运行。支持 macOS 26.0 及以上的 Apple 芯片 Mac。原生 SwiftUI 窗口可调整大小，使用相同的词库、学习规则和 Kokoro 离线语音。词链、标记与偏好保存在这台 Mac。

点击周围的词卡前往关联词，点击中心词卡打开详情。也可以用方向键选词、回车前往、Esc 返回、⌘F 找词、R 朗读。连接实体手柄后可使用与 iPad 相同的按键。

## Apple Watch

手表版支持 watchOS 11 及以上。可在同一个工程选择 `SpiderWordWatch` 和手表模拟器运行。安装 `WordWeb` 到配对的 iPhone 时，构建产物包含配套的手表 App。

四宫格左上可点按重读当前词，点另外三格可前往关联的名词、动词或形容词，并自动朗读一次。向左滑看例句，英文句中会标出当前词；点例句可朗读，转动数码表冠可滚动。向右滑进入设置，可切换来路／去路和浅色／深色，也可调节朗读速度与音量。手表版默认浅色，会记住手动选择的外观。

手表首版把 7,000 条 Kokoro `af_heart` 单词语音存为一份带索引的 24 kbps 单声道 AAC 文件。全部词图、中文释义和双语例句随包提供，英文例句用 watchOS 的英语语音朗读。Debug 构建用于验证隐藏时钟的全屏布局，Release 构建给系统时间留出顶部空间。

词库数据更新后，从仓库根目录运行以下命令重生成手表资源。音频脚本用于构建资源，其 Python 依赖无需安装在手表上。更新 Kokoro 资源的顺序见[离线朗读资源说明](scripts/Kokoro-resources.md)。

```sh
python3 SpiderWordIOS/scripts/generate-watch-library.py
python3 -m venv /tmp/spiderword-watch-audio-venv
/tmp/spiderword-watch-audio-venv/bin/python -m pip install numpy onnxruntime
/tmp/spiderword-watch-audio-venv/bin/python SpiderWordIOS/scripts/generate-watch-audio.py
```
