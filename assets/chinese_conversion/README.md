# 简繁转换表（派生数据）

`assets/chinese_conversion/` 下的四个 JSON 由 `tools/build_chinese_dictionary.py`
生成，源数据是同版本 [BYVoid/OpenCC, ver.1.1.9](https://github.com/BYVoid/OpenCC/tree/ver.1.1.9/data/dictionary)
的 `TSCharacters`、`STCharacters`、`TSPhrases`、`STPhrases`（Apache-2.0，原文见
`assets/licenses/opencc.txt`）。

- `ts_chars.json` / `ts_phrases.json`：繁体 → 简体。
- `st_chars.json` / `st_phrases.json`：简体 → 繁体。
- 结构为 `{"源":"目标"}`；先按词组最长匹配，再退回单字映射。

重建方式（`ST*` 直接取本仓库已附带的 `assets/opencc/`，`TS*` 从上面固定版本的标签下载）：

```powershell
python tools/build_chinese_dictionary.py TSCharacters.txt STCharacters.txt TSPhrases.txt STPhrases.txt
```

生成时的两条约束：

1. **只保留等长映射**：单字一对一、词组配对字符数相同，且按 UTF-16 码元计算。
   这样转换前后的字符数完全一致，阅读锚点、书签偏移、划线批注区间都能直接沿用。
2. **人工校正**：生成脚本里的 `OVERRIDES` 修正少量常见误转（`乾隆` 不转、`皇后`
   不转、`面条 → 麵條` 等），仍保持等长。

转换只在阅读页显示时执行（`lib/chinese_conversion.dart`），不改写缓存正文、
原书文件、书签摘录或朗读位置。
