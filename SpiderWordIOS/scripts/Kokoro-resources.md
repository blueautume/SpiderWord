# 再生成离线朗读资源

App 直接使用仓库中的 `KokoroResources/`。更新词库或重新制作资源时，在 `SpiderWordIOS/` 下执行以下命令。示例使用 Python 3.13，并将工具环境与发布文件放在临时目录。

```sh
work="$(mktemp -d)"
python3.13 -m venv "$work/venv"
"$work/venv/bin/pip" install kokoro-onnx==0.6.1 onnxruntime==1.32.0 phonemizer==3.6.0 espeakng-loader==0.2.4
release=https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0
curl -fL "$release/kokoro-v1.0.int8.onnx" -o "$work/kokoro-v1.0.int8.onnx"
curl -fL "$release/voices-v1.0.bin" -o "$work/voices-v1.0.bin"
"$work/venv/bin/python" scripts/generate-kokoro-resources.py --assets "$work"
```

脚本会校验两个上游文件的 SHA-256，按原始字节复制 INT8 ONNX，并将 `af_heart` 单独导出为小端 Float32 数组，形状为 510 × 1 × 256。制作索引时使用依赖随附的 eSpeak NG 声音数据和美式英语设置。可用 `--jobs 1` 限制资源占用。已下载的两个发布文件也可以通过 `--assets` 直接指定。[上游发布](https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0)

## 词库和分段

索引覆盖头词、派生词和整句例句，也收录每句中可能出现在候选词卡上的原拼写，包括大小写、连字符和屈折变化。按完整英文文本查询，去除首尾空白。单独朗读 DNA、RNA、etc 或 pres 时使用与网页版一致的展开形式。整句通过一次美式英语前端转换，以保留上下文和标点。

`speech.sqlite3` 的 `user_version` 为 1。每个 `tokens` BLOB 是一段连续的 UInt8 音素编号。查询须按 `ordinal` 从零递增处理。

```sql
SELECT tokens, pause_samples FROM segments WHERE text = ? ORDER BY ordinal;
```

对每段前后各加一个零后，按 Int64 传给模型的 `tokens` 输入。原始音素数为 n 时，`style` 使用声线的第 n − 1 行（从 0 开始）。`speed` 为单个 Float32，原音使用 1.0。模型输出 24 kHz 单声道浮点样本。上游按每段 60 dB 阈值、2,048 样本居中窗口和 512 样本步长修剪首尾，再拼接 `pause_samples` 指定的静音。这个模型只输出音频，所以段内标点由模型发音处理。索引保留上游的切段结果，最后一段的附加停顿为零。

生成完成前会校验每个朗读文本都有音素、每段长度为 1 至 510 个编号，以及 SQLite 文件的完整性。模型、声线和索引全部校验通过后才写入资源目录。
