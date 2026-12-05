# 文字阅读对齐计划（第二批 · 增量）

**目标：** 只做「文字阅读」这一条线的对齐修补，把与 `E:\my_code\legado-with-MD3` 的差距收敛到可接受范围。每项独立可发布、可回滚，单项 1–4 人日，不引入渲染内核重写。

**不在范围（明确踢掉）：** 漫画阅读器、视频播放、音频书播放、AI 净化／改写／对话、章节机器翻译、投屏 Cast、Web 服务（浏览器访问书架）、无障碍朗读服务。这些属于另一条产品线，见 `docs/READER_LEGADO_MD3_PLAN.md` 以外的讨论。

**技术栈：** Flutter／Dart（显示与交互）+ Android 原生 Kotlin（书源规则唯一实现）。不改 iOS／HarmonyOS 上已有的本地阅读能力。

---

## 0. 统一约束

1. **书源规则只改原生**：`android/.../booksource/` 是唯一解析器，Flutter 侧不新增第二套规则解释逻辑（`docs/BOOK_SOURCES.md` 的原则）。
2. **UI 一律走现有组件族**：`ArchiveFeaturePage` + `featurePadding`、`ContentPanel`、`ArchiveSection`、`showJellySheet`、`confirmNovelAction`、`ReaderValueSlider(stepper: true)`，不新增弹层实现。
3. **设置字段三件套**：新增任何偏好都要同时进 `ReaderPreferences` 序列化、`ReaderBookStyle` 单书覆盖白名单、`library_backup.dart` 备份字段，并补默认值校验。
4. **显示层转换不得改坐标**：任何文本变换（简繁、标点挤压）只能在渲染前处理，源字符锚点仍按原文映射，否则阅读位置会漂移。
5. **验收命令**（沿用现有约定）：
   - 根目录 `E:\flutter\bin\flutter.bat analyze`
   - `workdir = E:\my_code\wenku\test\book_source_metadata`，`E:\flutter\bin\flutter.bat test`
   - Android：`android> .\gradlew.bat :app:testDebugUnitTest --tests '*BookSource*Test'`

---

## 1. M1：纯配置与渲染（约 6 人日）

### 1.1 简繁转换 —— 已完成
- **现状（实施前）**：`reader_preferences.dart` 有 `italic`／`textWeight`，无阅读器级文字转换；正文只有 `ChineseText` 按界面语言（香港／台湾）做区域转换，无法单独指定。
- **legado 参考**：`ReadSettings.chineseConverterType`（0 不转换 / 1 繁→简 / 2 简→繁）与 `E:\my_code\legado-with-MD3\app\src\main\java\io\legado\app\utils\ChineseUtils.kt`；正文处理管线在 `...\app\help\book\ContentProcessor.kt`。
- **落地方式**：
  - 新增 `lib/chinese_conversion.dart`：`ReaderChineseConversion{follow,toSimplified,toTraditional}`、词组最长匹配 + 单字兜底的 `ChineseConversionTables`、按需加载与同步 `apply`。
  - 数据 `assets/chinese_conversion/{ts,st}_{chars,phrases}.json`，由 `tools/build_chinese_dictionary.py` 从 OpenCC ver.1.1.9 生成，只保留 **UTF-16 等长** 映射并带少量人工校正，因此转换前后字符数一致，锚点/书签/批注偏移无须重算。
  - 接入点：`_filterReaderText`（正文）、`_displayBook` / `_displayChapterTitle`（目录与章标题）、整书查找的 `transform`、偏好与单书样式、备份。
  - **与既有转换统一**：显式模式生效时阅读页按 `_readerTextRegion = 'CN'` 渲染；正文跳过 `localizedAsync`，阅读页与目录／查找弹层用 `ReaderTextRegion` 继承覆盖界面区域，保证只转换一层，不与界面语言叠加（不用 `Localizations.override`，避免测试环境缺少中文代理时打断 `SelectionArea`）。
- **已覆盖的验收**：默认值兼容（`follow` 不写入 JSON，旧字段 0/1/2 可迁移）、布局标识随模式变化、单书样式往返、17 项新增测试、全量 223 项回归通过。
- **遗留**：全角／异体字未覆盖的字符原样保留；第三方转换表按需加载，首帧可能先按原文显示。

### 1.2 页眉页脚值类型补齐 —— 已完成
- **现状（实施前）**：`ReaderTipValue` 有 13 种值，但渲染处一律用 `fixedHeaderTips`／`fixedFooterTips` 常量，`headerTips`／`footerTips` 偏好没有界面入口；页码、章序所需的 `pageIndex`／`pageCount`／`chapterIndex`／`chapterCount` 也从未填充，两个值类型实际不生效。
- **落地方式**：
  - `ReaderTipValue` 增 `wholeBookPage`（整书页码）、`wholeBookPageAndProgress`（整书页码 + 进度），自定义模板增 `{WholeBookPage}` / `{WholeBookPageSize}`。
  - 新增纯函数 `estimateWholeBookPage`：已知章用真实页数，未读章用已知平均值补齐，返回 1 起的页码与总页数；没有分页数据时返回 `(0, 0)`，格式化留空。
  - `_tipContext` 统一填充书名、章名、章序、章内页码、进度与整书估算；分页模式的章内页码通过 `ReaderPagedView.refineTipContext` 合入；`_pagedReady` 记录每章实际页数。
  - 渲染改用偏好里的 `headerTips`／`footerTips`（全为「不显示」时回落到固定布局）。
  - `reader_header_footer_page.dart` 增加三槽选择器与自定义模板输入。
- **验收**：`reader_tip_values_test.dart` 15 项（估算公式与边界、各值类型格式化、模板占位、偏好往返）。

### 1.3 页眉页脚槽位样式 —— 已完成
- **现状（实施前）**：信息条只有字号与颜色，`headerFont`／`headerBold`／分隔线一类 legado 选项没有对应实现。
- **落地方式**：`ReaderPreferences` 增 `tipWeight`、`tipItalic`、`tipDivider`；`styleTip` 把字重与斜体合进信息条样式；`ReaderTipStrip` 增 `divider`／`dividerOnTop`，按线色 22% 透明度画在页眉下沿或页脚上沿；字体族仍跟随阅读字体，字号沿用 `statusFontSize`；单书排版继承共享的页眉页脚配置。
- **验收**：样式合成、序列化默认值省略、单书继承三项测试。

### 1.4 正文文字效果：阴影与下划线样式 —— 已完成
- **现状（实施前）**：`lib/` 内 `textShadow`／`dotted` 均 0 命中；`reader_underline.dart` 只服务划线批注。
- **legado 参考**：`textShadow`、`shadowRadius/Dx/Dy`、`underline`、`dottedLine`、`underlineColor/Height/Padding`。
- **落地方式**：`ReaderPreferences` 增 `textShadow`、`shadowRadius`（0–12）、`shadowDx/Dy`（±6）、`shadowOpacity`（0–1）、`ReaderTextUnderline{none,solid,dotted,dashed}`、`underlineThickness`（0.5–3）；`applyTextEffects` 统一产出 `TextStyle.shadows` 与 `TextDecoration`，在 `paragraphStyle` 一处作用，测量与绘制共用；设置入口在 **阅读设置 → 正文 → 文字效果**；单书样式、布局标识、备份一并接入。
- **取舍**：`underlinePadding` / `underlineExtend` / `dottedBase` 这类需要自绘基线的参数暂不开放，先覆盖 legado 的主路径；阴影与下划线都不参与行高，分页结果与关闭时一致。
- **验收**：新增 `reader_text_effects_test.dart` 11 项（默认关闭、阴影几何与浓度、三种线型、序列化往返、越界拒绝、布局标识、单书样式）。

### 1.5 标题样式补齐 —— 已完成
- **现状（实施前）**：只有 `titleScale`／`titleWeight`／`titlePosition`／上下留白，字号只能跟正文按倍数走。
- **落地方式**：增 `titleSizeRelative`（默认跟随正文）、`titleSize`（10–40 pt，关闭跟随后生效）、`titleDivider`（章名下细线）；`titleStyle` 按开关选择倍数或固定磅值；分页与滚动两处的章名渲染都补了分隔线；布局标识与单书样式一并接入。
- **取舍**：legado 的 `titleSegType`／`titleSegDistance`／`titleSegScaling`（分卷分隔）在本项目里只渲染章名，不渲染卷名，因此用统一的细线代替，不引入卷名绘制。
- **验收**：`reader_title_style_test.dart` 8 项（倍数、固定值、字重与弱化色、序列化、越界、布局标识、单书样式）。

---

## 2. M2：排版与离线（约 8 人日）

### 2.1 中文排版开关 —— 评估后改为「标点挤压」并已完成
- **评估结论**：原计划的「行首行尾禁则」在 Flutter 里由 SkParagraph 的 ICU 换行规则处理（UAX #14 自带 CJK 禁则），应用层再实现一遍只会与引擎打架；「整行/末行两端对齐」也只能通过 `TextAlign` 表达，末行单独对齐没有公开接口。因此不做这两项。
- **实际交付**：`compressPunctuation`（连续重复的全角标点压成一个）——纯显示层替换，把多余标点换成零宽空格 U+200B，**长度不变**，锚点、书签、批注与查找偏移照旧；不同标点相邻（`，。`）、`……`、`——`、英文标点都不动。管线顺序：净化 → 简繁 → 标点挤压。
- **验收**：`reader_punctuation_test.dart` 7 项；开关进偏好、单书样式与布局标识。

### 2.2 预下载章数 —— 已完成
- **现状（实施前）**：只有 `_prefetchAdjacent` 维护相邻 1 章的显示缓存，没有「预取正文」概念。
- **落地方式**：`ReaderPreferences` 增 `preDownloadAhead`（0–20，默认 1）与 `preDownloadBehind`（0–10，默认 0）；新增纯函数 `preDownloadTargets` 计算章序；阅读页在切章与偏好变化时排队预取正文（`repository.chapterContent` 会写进离线缓存），并发上限 4、按 `_contentGeneration` 让旧队列失效、离线/本地书/无稳定章节 ID 跳过、失败静默重试；显示缓存（分页）仍只保留相邻章，不因预下载涨内存。
- **验收**：`reader_pre_download_test.dart` 6 项（目标顺序、首尾截断、关闭、负数、默认值与范围校验）。

### 2.3 整书缓存（离线全本）
- **现状**：`offline_widgets.dart` 有单本缓存统计与管理；无范围选择、无批量队列。
- **legado 参考**：`ui/book/cache` + `CacheRangePreview`（起止范围、已缓存、待缓存）。
- **改法**：缓存弹层增加范围（全书／前 N 章／仅未缓存）、并发数与进度、失败重试、断点续传；统计沿用 `OfflineBook.cachedCount`。
- **验收**：中断后续跑不重复；缓存完成与目录页「已缓存」标记一致。
- **产品待定**：整书**导出**（TXT/EPUB）。README 现明确「不提供整书文件下载或导出」，若要做需单独决策，本计划不排期。

---

## 3. M3：工具与互通（约 10 人日）

### 3.1 书源调试器 —— 已完成（阶段级）
- **现状（实施前）**：`book_sources_page.dart` 的「调试已保存规则」只给链路结论，看不到每段耗时与返回规模。
- **落地方式**：新增 `lib/book_sources/book_source_debug_page.dart`：按「搜索 → 详情 → 目录 → 正文」逐段执行，记录耗时、条目数、首末条、正文长度与前 400 字；单段失败只标记该段，不中断后续；支持一键复制整份记录便于反馈。入口在书源行菜单「打开调试器」。
- **边界**：逐**规则**的中间值仍在 Kotlin 引擎里，本页给出的是阶段边界（入参、返回、耗时、错误）。要做到规则级输出需要在原生 `BookSourceEngine` 增加按规则回传，属于原生改动，本轮未做。
- **验收**：`book_source_debug_test.dart` 2 项（阶段标签与失败信息）。

### 3.2 Legado 备份导入（规则类） —— 已完成核心，入口待原生文件选择器
- **现状（实施前）**：`library_backup.dart` 是自有 v1 JSON，不认 legado 备份 zip。
- **落地方式**：新增 `lib/legado_backup_import.dart`：
  - `legadoBackupEntries` 解 zip（支持嵌套目录、大小写不敏感、取 basename 首个）；
  - 书源 → `BookSourceStore.importText`，替换净化 → `ReplaceRuleStore.importText`，TXT 目录规则 → `TxtTocRuleStore.importText`，字典规则 → `parseLegadoDictRules` + `DictRuleStore.add`；
  - 报告含 `imported`／`skipped`／`failed` 与一句话摘要；`bookshelf`／`bookmark`／`readRecord`／`rssSources` 等依赖书源匹配的文件逐条写明不导入原因。
- **未做**：备份页的「导入 .zip」入口需要原生的二进制文件选择通道（现有 `LocalPlatform.importBackup` 只返回文本），属于原生改动，等通道就绪后接上即可，解析与落库已可用。
- **验收**：`legado_backup_import_test.dart` 5 项（四类规则导入、跳过说明、嵌套目录、空备份报错、字典脏数据）。

### 3.3 订阅源编辑 —— 已完成编辑，正文仍走网页视图
- **落地方式**：订阅源行菜单改为「编辑名称与分组 / 删除订阅源」，编辑弹层用 `CupertinoTextField` 写名称与 `sourceGroup`，保存复用原有 `_save`（同一份 SharedPreferences）。
- **未做**：正文进阅读器需要在书源管线之外再建一条「纯文本书」通道（`Novel` + repository），与现有本地文本导入重复度高，留待后续单列。
- **验收**：`flutter analyze` 无新增问题；列表标题、分组副信息与 Legado 订阅源字段保持一致。

---

## 4. 里程碑与顺序

| 里程碑 | 内容 | 人日 | 可独立发布 |
| --- | --- | --- | --- |
| M1 | 1.1–1.5 配置与渲染 | ≈6 | 每项单独发 |
| M2 | 2.1–2.3 排版与离线 | ≈8 | 2.3 可单独发 |
| M3 | 3.1–3.3 工具与互通 | ≈10 | 每项单独发 |

合计约 **24 人日（单人约 5 周）**。建议顺序：1.1 → 1.4 → 1.2/1.3 → 1.5 → 2.2 → 2.3 → 2.1 → 3.2 → 3.3 → 3.1（3.1 最重且只影响自用调试，放最后）。

---

## 5. 与既有文档的关系

- `docs/READER_LEGADO_MD3_PLAN.md`：翻页动画、图片解析、在线段评、换源、净化总览的**大件**方案，本计划不重复；段评与页眉页脚已被其部分落地，本计划只补剩余字段。
- `docs/BOOK_SOURCES.md`：书源规则覆盖与限制的权威记录，3.1 落地后同步更新「尚不支持」段落。
- `docs/READER.md`、`docs/READER_RULES.md`：用户可见说明，每项完成后补对应章节。

---

## 6. 明确不做（本轮）

| 能力 | 不做的理由 |
| --- | --- |
| 漫画书源阅读器 | 独立渲染栈（图片网格、双页、章节预取），非文字链路 |
| 视频／音频书播放 | 需要 ExoPlayer 级别播放器与媒体 UI |
| AI 净化／改写／对话 | 引入外部模型依赖与计费，超出阅读器职责 |
| 章节机器翻译 | 同上，且与「双语显示」现有设计冲突 |
| 投屏 Cast | Android-only，与跨端架构冲突 |
| Web 服务（浏览器访问） | 独立服务端栈，安全面大 |
| 无障碍朗读服务 | 依赖 Android 无障碍框架，需单独产品设计 |
