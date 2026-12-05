# 阅读页面对齐计划（第三批）

**目标：** 补齐阅读页面与 Legado 的剩余差距，优先做可独立验证、不引入渲染内核重写的项。

**方法说明：** 本批开工时先复核了上一轮的差距表，发现两项判断有误——详见「已对齐（无需再做）」。

---

## 已对齐（无需再做）

上一轮用中文字面量（「脚注」「尾注」）检索，漏判了已经实现的能力：

- **EPUB 脚注 / 尾注弹窗**：`pages.dart#_openEpubNote` + `showReaderNote`，`ReaderContent.notes` 存正文，`ReaderNoteReference` 在渲染层生成可点区域，`ReaderAnnotations.onNote` 触发。
- **EPUB 内部链接跳转**：`epub-link:` 前缀走 `navigationTarget` / `BookNavigationEntry`，找不到目标时提示「原书链接的目标暂时无法定位」。
- **注音（ruby）**：`ReaderRuby` + `epub_rich_text` 解析，94 处引用。
- **图片点击行为**：`ReaderImageTap{open, switchChrome, none}` 早已存在。

---

## 1. 电子墨水模式 —— 已完成

- 新增 `lib/eink_preferences.dart`：`EinkPreferences{enabled}`，存取键 `einkMode.v1`；`wrap()` 在开启时包一层 `ColorFiltered`，矩阵为 Rec.601 亮度权重 × 1.25 对比增益，Alpha 透传。
- `LibraryState`：新增 `_eink` 与 `setEink`，走同一条 `_queuePositionWrite` 队列；`effectiveReduceMotion` 现在包含电子墨水，开启即全局关动画。
- `main.dart`：`EinkScope` 包在 `PerformanceScope` 内层，`ColorFiltered` 包住整个应用内容，阅读器与书架一起生效。
- 备份：`einkMode.v1` 进入 `LibraryBackup` 的偏好白名单与校验分支，恢复时合并。
- 设置：低性能页新增「显示与刷新 → 电子墨水模式」。
- 与低性能预设**互不写入**：开电子墨水不会改 `lowPerformanceMode`。

## 2. 夜间正文插图处理 —— 已完成

- 新增 `ReaderImageNightMode{none, dim, invert}`（对齐 Legado `imageNightMode` 的 0/1/2）与 `imageNightDim`（0–1，默认 0.35）。
- `ReaderPreferences.imageNightFilter(bool dark)`：白天或「不处理」返回 null；`dim` 按保留比例缩放 RGB，`invert` 取反 RGB。
- 渲染：`pages.dart` 的正文插图外面包 `ColorFiltered`，只作用于正文插图，不影响封面与插图查看页（那是用户主动打开的）。
- 设置：阅读设置「正文 → 插图 → 夜间插图」，选「降低亮度」时出现「压暗程度」滑块。
- **不进 `layoutKey`**：与 `imageTap` 一致，改它不会重置阅读位置。

## 3. 听书迷你悬浮条 —— 已完成

- 新增 `lib/listening/floating_bar.dart`：`ListeningMiniBar` 监听 `controller.snapshot`，只在会话活跃时出现，显示章节名、当前朗读段落（截断）、播放/暂停与关闭；准备中显示「正在准备语音…」，失败显示错误，睡眠定时显示剩余分钟。
- 阅读页 `_readerScaffold` 的 Stack 里以 `Positioned` 浮在正文上方、dock 之上，**不受控件显隐影响**——控件收起时仍可暂停或停止。
- 点整条打开完整听书面板（复用 `_listen`）。

## 4. 双指捏合调字号 —— 已移除

> **2026-12-03 追加：按用户要求移除。** `lib/reader_pinch.dart`、`ReaderPinchSurface` 在阅读页的接入、两份测试（`reader_pinch_test.dart`、`reader_pinch_gesture_test.dart`）与发布清单条目一并删除。阅读页不再响应双指捏合，字号只通过阅读设置里的「字体大小」滑块调整。下方描述保留为当时的实现记录。

- 新增 `lib/reader_pinch.dart`：
  - `pinchReaderFontSize(base, scale)` 纯函数，按比例缩放并夹在 10–27 之间，结果对齐到 0.5；非法比例（0、负数、NaN、Infinity）原样返回当前字号。
  - `pinchReaderDeadZone`（0.02）避免手指轻微抖动就改字号。
  - `ReaderPinchSurface` 用 **`Listener` 自己跟踪指针**，不注册任何手势识别器——翻页、滚动、选字的竞技场完全不受影响。只有同时按下两指才进入调整，第二根手指抬起即结束。
- 接入阅读页：包在 `ReaderTouchSurface` 与 `ReaderTapSurface` 之间；拖动中 `_applyTypography(persist: false)` 预览，松手提交保存；进入双指时给一次选择震动。

## 5. 长图策略 —— 已完成

- `ReaderPreferences` 新增 `imageMaxHeightRatio`（0.3–1，默认 1 表示不限），只在不等于 1 时写入记录。
- `ReaderIllustrationFrame` / `ReaderIllustration` 增加 `maxHeightRatio`：
  - 有界高度时按比例收窄可用高度，`resolve` 的 `scaleDown` 自然把超屏图压到范围内。
  - 滚动模式没有有界高度，用屏幕高度作基准，超屏图按比例缩小并居中，**不裁切、不拉伸**。
- 阅读设置「正文 → 插图 → 插图最大高度」，值显示为「不限」或「N% 屏高」。

## 6. 双指捏合的取舍 —— 已移除（结论保留）

> 手势随第 4 项一起移除；下面的取舍结论仍适用于将来任何「一种手势做两件事」的设计。

原计划让双指同时支持「捏合调字号」和「上下平移调亮度」。实测表明两者无法可靠区分：**手指总是先后移动**，两指同时下移时中途会出现「间距变大」的瞬时状态（80 px 间距下移 60 px 会瞬间变成 100 px），任何基于单帧的判定都会把它当成放大。

- 曾尝试「净变化比较」「延后一帧判定 + 结束兜底」「意图锁定」，均无法同时通过「捏合」与「平移」两类用例。
- 最终取舍：**双指只调字号**，亮度保留左侧边缘的专用手势。一种手势只做一件事。
- 补充修正：松手时用两指的**最终间距**再算一次净比例，落在死区内就回滚到起始字号——这样两指上下滑不会留下误改的字号。

## 7. 对话 / 旁白分色 —— 已完成

Legado 的「多角色」依赖角色识别，本项目没有 AI 能力。落地为可预测的近似：

- `speechIsDialogue` 纯函数：去掉首尾空白后以成对引号（`「」『』“”‘’""''`）开始并结束即算对话。
- **按整个段落判定**，长对话拆成多段后每段都保持标记，不会出现「前半段算对话、后半段算旁白」。
- `SpeechSegment` 新增 `dialogue`；`speechRecoverySegments` 与 `speechWithLanguages` 都会透传。
- `ListeningStore.dialogueVoice/saveDialogueVoice`：只接受同一朗读引擎、非 `@default`、可用的音色，避免跨引擎破坏缓存与语种匹配。
- `ListeningController._voiceForSegment`：对话段落优先对话音色，否则回落到分语言音色；`setDialogueVoice` 保存游标后重新规划当前段落。
- 听书面板新增「对话音色」选择器（`_DialogueVoicePicker`，`controller.allVoices()` 列当前引擎全部音色）。

## 8. TalkBack 阅读语义 —— 已完成

正文是自绘的，读屏原本拿不到任何文字。

- 新增 `lib/reader_semantics.dart`：
  - `readerSpokenParagraph` 去掉 HTML 注释、`[插图]`、零宽字符（含标点挤压留下的 U+200B），折叠空白，空段落返回 null。
  - `readerSpokenChapter` 拼上「第 N 章，共 M 章」，标题为空时用「未命名章节」。
  - `readerSpokenProgress` 用百分比播报。
- 段落：`ReaderParagraph` 外包 `Semantics(container: true, label: ...)`。
- 章节标题：`_scrollHeading` 外包 `Semantics(header: true, label: ...)`，读屏会先报位置再读标题。

## 仍缺（按成本排序）

| 能力 | 说明 |
| --- | --- |
| iOS / Google 卷曲翻页 | 完整网格实现，8–15 人日 |
| 行内图精确占位 | 正文图片目前是独立段落，嵌进文字流中间要改自绘排版 |
| 朗读背景音 | 需要在 `listening/audio_output.dart` 里叠加音轨 |
| 投屏 Cast | 仅 Android |

## 验证

- `test/book_source_metadata` 全量 **374 passed / 4 skipped**。
- 新增 `eink_mode_test.dart`（6 项）、`reader_image_night_test.dart`（10 项）与 `listening_mini_bar_test.dart`（4 项）。
- `flutter analyze`：`lib/` 无新增告警（剩余 7 条均为既有）。
