# 阅读器「标题处理 + 正文排版」对标 RM（第1章 / 穿越者 页）

> 对象：RM 2.3.5B3 阅读页截图 ↔ 本项目 `wenku8_flutter` 的阅读排版系统。
> 结论：**能参考，而且绝大部分已内置**——本项目已经是"小章号 + 大标题"两行结构，正文的缩进/两端对齐/行距/段距/字距/字重/衬线字体都可配。真正要补的只有 3 个小点。

---

## 1. 截图排版拆解（按相对比例估算，F = 正文字号）

| 元素 | 观察 |
|---|---|
| 正文 | 中文衬线（宋体/思源宋体系）；字号约 19–20；**首行缩进 2 个字**；**两端对齐**；行距约 1.5–1.6 F；段间距约 0.5–0.7 F（段与段有明显空隙）；轻微字距 |
| 标题 | 两行：`第1章`（小，约 0.72 F，常规字重，深色）+ `穿越者`（大，约 1.4 F，加粗）；左对齐；标题下留白约 1.5 F |
| 页脚 | 右下 `本章剩余 6 页`（按章剩余页数） |

---

## 2. 本项目的标题结构（`pages.dart :: _scrollHeading`）

本项目**已经是两行标题**，和 RM 结构一致：

```
第 N 章                         CH.001 / TEXT      ← 小号灰字(12px,.65) + 右侧编码
（空 12px）
穿越者                                            ← prefs.titleStyle：fontSize*titleScale, titleWeight
```
- 小章号行：`fontSize: 12`、`alpha .65`、文本固定 `第 N 章`（按**序号**），并带右侧 `CH.xxx / TEXT` 码。
- 标题行：`prefs.titleStyle(...)` = `fontSize * titleScale`、`titleWeight`、`titlePosition` 控制对齐。
- 上下留白：`titleTopSpacing` / `titleBottomSpacing`。

**与 RM 的差异**：RM 的章号是"真实的 第1章"，字更大更黑、**没有右侧 CH 码**；本项目是"第 N 章"序号 + 灰色 + 右侧编码。这是观感上最直接的差别。

---

## 3. 参数对照表（截图 → 本项目可配置字段）

字段都在 `lib/reader_preferences.dart`（`ReaderPreferences`），并有范围校验。

| 截图特征 | 本项目字段 | 建议值（复刻 RM） | 范围/默认 |
|---|---|---|---|
| 正文字号 | `fontSize` | 19–20 | 10–27 |
| 行距 | `lineHeight` | 1.55 | 1.3–2.2 |
| 首行缩进 2 字 | `indentCount` | 2 | 0–4（0=不缩进） |
| 两端对齐 | `justify` | true | 默认 false |
| 段间距 | `paragraphGap`（+`paragraphGapOverride`） | 10–12 | 0–32，默认 12 |
| 字距 | `letterSpacing` | 0.1–0.3 | -0.5–3，默认 0.1 |
| 字重 | `textWeight` | regular | light/regular/medium/bold |
| 标题字号 | `titleScale` | 1.3–1.4 | 0.6–2.5，默认 1.2 |
| 标题字重 | `titleWeight` | bold | 默认 bold |
| 标题对齐 | `titlePosition` | start | start/center/hidden |
| 标题上留白 | `titleTopSpacing` | 0 | 0–200 |
| 标题下留白 | `titleBottomSpacing` | 24–30 | 0–200，默认 28 |
| 衬线字体 | `typeface` | Noto Serif SC / 思源宋体 / 汇文明朝 | 字体库已有 |

**等价写法（在阅读设置/本书排版里一键套用）：**

```dart
prefs = prefs.copyWith(
  fontSize: 19.5, lineHeight: 1.55,
  indentCount: 2, justify: true,
  paragraphGap: 12, paragraphGapOverride: false,
  letterSpacing: 0.2, textWeight: ReaderTextWeight.regular,
  titleScale: 1.35, titleWeight: ReaderTextWeight.bold,
  titlePosition: ReaderTitlePosition.start,
  titleTopSpacing: 0, titleBottomSpacing: 28,
);
// typeface 选一个衬线：Noto Serif SC / 思源宋体
```

> 说明：这些是"本书排版"（`ReaderBookStyle`）与全局偏好都支持的字段，改设置即可，无需改渲染代码。

---

## 4. 需要改代码才能 100% 对齐的 3 点

1. **小章号行**（`pages.dart _scrollHeading` 里那行 `AppText('第 N 章', fontSize:12, alpha .65)` + 右侧 `ArchiveCode('CH.xxx / TEXT')`）
   - 现状：固定 12px 灰、序号化"第 N 章"、右侧带编码。
   - 对齐 RM：改为**用目录里的真实章节标签**（如"第1章/第1话"）、字号/颜色可配（约 0.7 F、实色）、右侧 `CH 码` 可隐藏。
2. **标题文本来源**：`_displayBook.readingTitleFor(index)` 若含源里的"第1话 · 《书名》（校对版全本）作者…"这类前缀，会撑大标题；需要"剥离章号/书名前缀，只留章名（穿越者）"。
3. **`本章剩余 X 页`**：本项目目前没有"按章剩余页数"指示（有整体进度/页码）。可用分页缓存算出 `本章总页 - 当前页` 显示在页脚。

---

## 5. 结论

- **正文排版**：可参考，且**已全部可配**（缩进 2 字、两端对齐、1.5–1.6 行距、段距、字距、字重、衬线）——给一组参数即可 1:1。
- **标题**：本项目已是"章号 + 章名"两行结构，可配字号/字重/对齐/留白；要做到和 RM 完全一致，只需把"小章号行"从固定 12px 灰+CH 码改为**真实章号、可配字号颜色、去编码**（第 4 节第 1、2 点）。
- 页脚"本章剩余页"是唯一的结构性缺失（第 3 点）。
