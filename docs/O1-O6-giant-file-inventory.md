# O1 + O6 盘点：巨型文件拆分（本卡只盘点，不动代码）

- 状态：**纯盘点文档**，未移动任何代码
- 基线：`ec80c01`｜日期：2026-12-06
- 结论先行：`_ReaderPageState` 有 **9 个候选拆分块**（A–I；另有 J 生命周期，不建议拆），但要等卡 2 的测试合并后再动刀；拆分手段建议用 **mixin on State**（不改 widget 树、不改 setState 语义），一块一个 commit，回滚即 revert。

---

## 一、实测规模（可复核）

| 对象 | 规模 | 复核方式 |
|---|---|---|
| `lib/pages.dart` | 16,426 行 | `wc -l lib/pages.dart` |
| `class _ReaderPageState` | **9,642 – 16,426 行（6,785 行）** | `grep -n "class _ReaderPageState" lib/pages.dart`；其后到 EOF 无其他顶层 class |
| 该类方法数 | **163 个**，单方法中位数 **28 行**，最大 **278 行** | 见第二节表 |
| 该类状态字段 | 类头部 400 行内已声明 **79 个** | `_opening, _readerPreferences, _fontSize, _chapter, _currentContent …` |
| `lib/library_state.dart` | 4,612 行，**144 个方法**，**120 处 `notifyListeners()`** | `wc -l` / `grep -c` |

---

## 二、`_ReaderPageState` 可按职责切分的区块

行号区间是该块代表方法的实际位置（可逐条跳转核对）；「耦合点」一栏只写已核实的事实。

### 块 A 正文内容管线（加载 / 替换净化 / 分段渲染）

| 代表方法 | 行号 | 行数 |
|---|---:|---:|
| `_displayChapterTitle` | 9,761 | 24 |
| `_contentMedia` | 10,138 | 76 |
| `_loadReplaceRules` | 10,262 | — |
| `_stageChapter` | 11,136 | 44 |
| `_prepareDisplayContent` | 11,180 | 106 |
| `_loadContent` | 11,286 | **103** |
| `_prepareContent` | 11,389 | 94 |
| `_paragraphContent` | 11,953 | **147** |

区间跨度约 **9,761 – 12,100（≈2,300 行）**。
耦合点：读 `widget.novel`、写 `_chapter / _currentContent / _unfilteredContent / _replaceRules`；被块 B（分页）与块 F（回溯）直接依赖。

### 块 B 分页与排版度量

`_pagedLeaf`（12,497，**278 行，全类最大**）、`_pageBy`、`_pagedReady`、`_pagedReadingChanged`、`_horizontalFragment`（12,828，83 行）、`_restoreAfterLayout`（13,524，**174 行**）。
区间约 **9,929 – 13,700（≈1,600 行）**。
耦合点：与块 A 的分段结果强绑定（入参就是 `_currentContent` 的段落）；`_restoreAfterLayout` 同时读布局与阅读进度，是 A/B/G 三块的交汇点。

### 块 C 页面骨架与控件

`_readerScaffold`（15,178，**239 行**）、`_readerHeader`（13,975，91 行）、`_readerBottomControls`（14,652，**166 行**）、`_buildDockAction`（14,260，88 行）、`_settings`（16,105，89 行）、`_openReviews`（14,934，**127 行**）、`_autoFetchReviews`（14,857，77 行）。
区间约 **13,900 – 16,426（≈2,500 行）**。
耦合点：**`widget.` 引用 289 处**（实测），大部分集中在这一块 —— 它几乎对每个状态字段都有读取，是最难切的一块。

### 块 D 滚动阅读分支

`_article`（15,858，**247 行**）、`_scrollArticle`（15,634，**224 行**）、`_scrollParagraph`（15,517，117 行）、`_scrollHeading`（15,417，80 行）、`_readerScrollInformation`（15,089，89 行）。
区间约 **15,000 – 16,100（≈1,100 行）**。
耦合点：与块 B 共用位置换算（`_currentPosition`），但渲染路径独立（滚动 vs 分页），是**最适合单独成块**的一块。

### 块 E 听书与朗读跟随

`_listen`（10,752）、`_openListeningReader`（10,758）、`_suspendListeningFollow`（10,786）、`_listeningProgressChanged`（10,800）、`_listeningChanged`（10,839，**91 行**）、`_enableListeningFollow`（10,930）、`_revealListeningFragment`（10,957）、`_doubleTapListeningParagraph`（11,018）。
区间约 **10,752 – 11,135（≈380 行）**，8 个方法**连续排布、边界干净**。
耦合点：只依赖当前 `_chapter` 与朗读 service；不碰分页与控件。**最适合第一个动刀。**

### 块 F 前文回溯与章内查找

`_recallQuote`（13,347）、`_showFindMatch`（16,276）、`_findInChapter`（16,289）、`_revealMatch`（16,338，88 行）。
区间分散在两处（13,347 与 16,276–16,426），说明**回溯与查找在代码里是两套东西**，拆分时不要强行并成一块。
耦合点：`_revealMatch` 需要正文段落坐标（块 A）与当前滚动/分页位置（块 B/G）。

### 块 G 阅读进度与活动同步

`_currentPosition`（12,279，**104 行**）、`_readerPosition`（10,055）、`_syncReadingActivity`（9,899）、`_seekChromeSourceProgress`（14,468，96 行）、`_completeReadingAtEnd`（9,940）、`_presentReadingMoment`（9,987）。
区间跨度大（9,899 – 15,600）。
耦合点：`_currentPosition` 被 B/D/F 三块共用，是**全类耦合度最高的单个方法**，建议最后再动它。

### 块 H 预下载与缓存预热

`_preDownloadAround`（11,483）、`_deferContentWarmup`（11,518）、`_cacheCurrentChapter`、`_cachedDisplay`（10,111）。
区间约 **10,111 – 11,600（≈300 行）**。
耦合点：只依赖 repository 与离线缓存，**与 UI 无关**，迁出风险最低（和卡 6 的配额改动同一个落点，建议等卡 6 定稿后再迁）。

### 块 I 手势与自动翻页

`_contentTapAction`（10,398）、`_contentTap`（10,458）、`_previewContentTap`（10,435）、`_autoTick`（10,305）、`_scheduleAutoPage`（10,333）、`_startAutoScroll`（10,369）、`_stopAutoScroll`（10,384）、`_armPageAdvance`（9,923）、`_go`（11,057，79 行）。
区间约 **9,923 – 11,135（≈1,200 行）**。
耦合点：全部要读写位置（块 G）与分页状态（块 B），但彼此内聚。

### 块 J 生命周期

`initState`、`didChangeDependencies`、`didUpdateWidget`、`deactivate`、`activate`、`dispose`（9,642 – 10,600 一带，9 个方法）。
这一块**不建议拆**：Flutter 生命周期必须留在 State 本体，拆出去只会增加间接层。

---

## 三、耦合总览（决定拆分顺序的关键）

| 指标 | 实测值 | 含义 |
|---|---:|---|
| `setState(` 调用 | **34** 处 | 拆分后如果迁到 mixin，setState 仍可用（mixin on State），不需要引入新的状态管理 |
| `notifyListeners()` | **0** 处 | 阅读页自己不广播，靠 store + setState；说明迁出块时不需要额外建 notifier |
| `widget.` 引用 | **289** 处 | 大量逻辑直接读 widget 参数，块 C 之所以最难切就是这个 |
| 状态字段 | **79** 个 | 字段归属要在拆分时逐块确认，不能整块搬 |

**结论：耦合最重的三个是 `_currentPosition`（被 B/D/F/G 共用）、`_currentContent`（被 A/B/D/F 共用）、`widget.`（块 C 全量依赖）。拆分必须自「依赖别人的少、被别人依赖的少」的块开始。**

---

## 四、`LibraryState` 里适合迁往子 Store 的状态块

### 已核实的事实

- 4,612 行、144 个方法、**120 处 `notifyListeners()`**。
- **已经有 4 个通知通道**，但都是裸 `ChangeNotifier`，状态仍全部住在 `LibraryState` 里：

| 通道 | 声明位置 | 被调用次数 |
|---|---|---:|
| `_settings` | `library_state.dart:713` | 29 |
| `_application` | `:710` | 11 |
| `_appearance` | `:709` | 11 |
| `_readerSettings` | `:712` | 8 |
| 裸 `notifyListeners()` | — | 11 |

- 已有子 Store 先例：`ReadingActivityStore`（`reading_activity.dart:28`，527 行）、`ReadingMomentsStore`（`reading_moments.dart:252`，839 行）、`ReadingTouchStore`（`reading_touch_store.dart:72`，291 行）。

### 建议迁出的候选（按「通道已存在、状态内聚」排序）

1. **外观偏好**：把落在 `_appearance` 通道背后的字段（`_appTypeface`、`_appCustomFont`、`_glassBlur`、`_glassOpacity`、`_reduceMotion` 等，见 `:835-844` 一带）迁成 `AppearanceStore`，`LibraryState` 只保留转发。
2. **阅读设置**：`_readerTypeface`、`_lineHeight`、`_readerPreferences`、`_eink`、`_performance` 同理迁成 `ReaderSettingsStore`。
3. **订阅与更新**（`docs/` 里 subscription 相关方法成组）：迁成 `SubscriptionStore`，与卡 5 的数据草案同一方向。
4. **设置页杂项**（`_settings` 通道 29 次调用背后的一组开关）：迁成 `SettingsStore`。

**必须说明**：上面 3、4 两块的**字段级归属我没逐个核对**（需要把 144 个方法按前缀聚类再过一遍）。第 1、2 块有字段声明行号支撑，可直接复核。这条按卡规矩如实标注，不做推测性断言。

---

## 五、建议拆分顺序与回滚方式

| 步 | 拆哪块 | 为什么排这个位置 | 回滚方式 |
|---:|---|---|---|
| 0 | **先完成卡 2**（测试基建） | 没有测试兜底不许动刀（卡 8 的前置条件） | — |
| 1 | 块 H 预下载与缓存 | 与 UI 零耦合，< 300 行 | revert 单个 commit |
| 2 | 块 E 听书与朗读跟随 | 8 个方法连续、边界干净 | revert |
| 3 | 块 D 滚动阅读分支 | 渲染路径独立 | revert |
| 4 | 块 F 回溯与查找 | 与块 A/B 有坐标依赖，但可单测 | revert |
| 5 | 块 A 正文内容管线 | 依赖方最多，先做前面几步积累信心 | revert |
| 6 | 块 B 分页与排版 | 与 A 强绑定，必须在 A 之后 | revert |
| 7 | 块 I 手势与自动翻页 | 依赖 G/B | revert |
| 8 | 块 C 控件与骨架 | 289 处 `widget.`，最难，放最后 | revert |
| 9 | 块 G 进度与位置 | `_currentPosition` 是全类枢纽，最后收口 | revert |

### 落地手段（关键建议）

用 **`mixin on State<ReaderPage>`** 而不是新建 widget 或 Store：

```dart
mixin _ReaderListening on State<ReaderPage> { /* _listen, _listeningChanged … */ }
class _ReaderPageState extends State<ReaderPage>
    with _ReaderListening, _ReaderRecall, _ReaderPaging { … }
```

理由（每条都对着实测数据）：

1. `setState` 在类内 34 处使用 —— mixin 内**照样能用** `setState`，不需要改造通知机制（`notifyListeners()` 实测为 0，说明本来就不靠广播）；
2. 字段可以随 mixin 一起搬（`mixin` 可声明字段），79 个字段能按块逐个迁；
3. **不改 widget 树**，Marble/动画/热重载行为零变化，回归面最小；
4. 每个 mixin 一个文件、一次 commit，回滚粒度天然对齐。

**不建议**：一次性改成「阅读页 Store + 纯 UI」的大重构 —— 289 处 `widget.` 会被迫改写，风险与收益不匹配。

---

## 六、验收与复核方式

- 本文所有行号都可用 `grep -n` 复核；方法行数为「该方法起始行到下一个方法起始行」的差值（脚本口径见下）。
- 复核脚本：取 `_ReaderPageState` 区间（9642–16426），用两空格缩进的定义正则匹配方法名，按行差计算体量。
- 拆分实施前建议加一条 CI 检查：`wc -l lib/pages.dart` 超过阈值（例如 16,000）时告警，防止再涨回去。
