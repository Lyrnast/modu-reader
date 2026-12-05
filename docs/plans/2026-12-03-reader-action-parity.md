# 阅读页与详情页操作颗粒度对齐

**背景：** legado 的阅读页「更多操作」是 29 项平铺清单（`ReadBookContract.kt#MoreActionIds`），书籍详情页也有大量单项操作。本项目是「一个入口一个分类」。本批补的是**一次性动作**——针对"这本书这一章"的操作，不该埋在样式设置里。

**结论：6 项里 2 项已做、3 项确认不做、1 项本来就是好的（我一度误判并误改，已回滚）。**

---

## 已做

### 1. 阅读页「缓存本章」

- `ReaderMoreSheet` 的条目新增 `pinnable` 字段：一次性动作设为 `false`，列表里没有固定开关、没有拖动手柄，也不会进入底栏顺序。
- `pages.dart` 新增 `_cacheCurrentChapter`：只把当前章加入下载队列（`repository.download(book, chapterIds: {chapter.id})`）。已在缓存中、或整本任务正在跑时给出提示而不是重复排队。
- 效果：阅读中遇到要留存的章节不必回书架。

### 2. 阅读页「编辑正文」

- `OfflineNovelRepository.saveEditedChapter`：用人工编辑的段落替换已缓存章节的正文，走 `cache.saveChapter` 的原子写入。
- `lib/reader_content_editor.dart`：多行编辑器，空行分段，保存前校验非空。
- 只对**已缓存**的章节开放——联网书的正文以缓存为准，未缓存的章节没有本地副本可改；本地书引导到「本地书库」编辑。
- **代价写进了界面提示**：编辑的是纯文本，保存后本章的注音、强调、脚注标记会失效（段落结构变了，原字符区间全部作废）。

### 6. 详情页「复制目录链接」—— 本来就已对齐

开工时以为缺这一项，实际读过 `_openDetailActions` 才发现早就有了：

- `BookSourceRef.tocUrl` → `tocUrl` 局部变量；
- 菜单项「复制目录链接」，只在 `tocUrl.isNotEmpty && tocUrl != bookUrl` 时出现（目录页和详情页不同才值得复制）；
- 「复制本章链接」（`bookUrl#chapterId`）也已经在同一菜单里。

我一开始的判断错误，产生过一次误改（删掉了它的 `case 'copyToc'`），已完整回滚：`case 'copyChapter'` / `case 'copyToc'` / 两个 `_copy*Link` 方法都恢复原状，`lib/pages.dart` 的 analyze 结果回到开工前的状态。

所以这一项**不需要补**。

---

## 确认不做

### 「允许更新」（`allow_update`）

项目里 `自动更新`、`refreshToc`、`checkUpdate` 全部 0 处——**没有书籍目录自动更新机制**，这个开关没有作用点。加了就是一个永远不起作用的死设定。

要做的话得先实现"开书时检查目录更新"：网络请求、章节差异合并、阅读位置跟着章节平移、失败回退。那是一个独立功能，不是补一个开关。

### 「图片样式」（`image_style`）

读了 legado 的实现：`imageStyle` 是**书源规则里的字段**（`contentRule.imageStyle`），取值 `Book.imgStyleFull` / `Book.imgStyleSingle`，只在 `book.isImage || book.isPdf` 时自动生效——**这是图片书/漫画的显示模式**，不是普通小说的插图样式。

本项目不做漫画，文字阅读的插图可调项（最大高度、夜间处理、点击行为、EPUB CSS 尺寸）此前已经对齐。

### 「编码切换」（`charset`）

本项目在**导入时**解码并按 `localTxtEncoding` 转存正文，导入后不保留原始文件的读取路径。阅读页切换编码对已导入的书无法生效——除非重新导入。

legado 能阅读中切换，是因为它每次从文件读取并解码。这是存储模型的差异，不是漏做。

---

## 底部栏入口调整

### 开关层面：无需调整

逐个检查了 17 个开关的依赖处理，都规范：

| 开关 | 依赖 | 处理方式 |
| --- | --- | --- |
| 显示时间与电量 | 隐藏系统状态栏 | `AnimatedOptionSection(expanded: prefs.hideSystemStatus)` |
| 阅读信息字号 / 边距 | 显示时间与电量 | 嵌套 `AnimatedOptionSection(expanded: prefs.showStatusInfo)` |
| 阅读亮度滑块 | 亮度跟随系统 | `expanded: prefs.brightness != null` |
| 固定标题字号 | 字号跟随正文 | 条件渲染，仅在关闭跟随时出现 |
| 点按分区设置 | 分区点按翻页 | `AnimatedOptionSection(expanded: prefs.tapPaging)` |

「亮度跟随系统」的写入值也核对过：`copyWith(systemBrightness: true)` 会把 `brightness` 置 null，关闭时回落到 `.7`，开关显示与内部状态一致，没有出现"设了不生效"的情况。

### 做了三处调整

**1. 默认底栏换成高频组合**

从 `目录 / 书签 / 听书 / 换源 / 设置` 改为 `目录 / 书签 / 听书 / 查找 / 深浅色 / 设置`。

理由：换源和刷新是排障操作，阅读中不常用；查找和深浅色是随时要用的。换源仍可在右上角「更多」里找到并固定回来。

**2. 上限提成常量**

原来 `take(6)` 和 `clamp(1, 6)` 两处硬编码。现在统一为 `ReaderPreferences.maxDockActions`，改一处即可。

**3. 非固定项不再可能进底栏**

`_dockActionIds` 的 `known` 集合改成只收 `pinnable` 的条目——即使旧记录里混进了「缓存本章」这类一次性动作，也会被丢掉。

### 顺带改的措辞

`refresh` 的标签「刷新」→「重载本章」。原来和设置里的「净化」（替换规则）容易混：一个是重新抓取正文，一个是按规则改写正文。

## 验证

- 新增 `reader_dock_defaults_test.dart`（9 项）——默认动作数量/组成/无重复、上限范围、初始偏好、几个关键默认值、跟随系统亮度时 `brightness` 为 null。
- `test/book_source_metadata` 全量 **517 passed / 4 skipped**。
- `flutter analyze`：`lib/` 维持 7 条既有告警。

## 测试侧的一处修正

`book_detail_buttons_test.dart` 里原本有一个「菜单提供书源变量与书籍变量入口」用例，它直接调 `onPressed()` 走真实 `MethodChannel`，在 `flutter test` 环境拿不到原生书源引擎，必失败。

同一文件里已经有带 mock 的「书源变量入口读取变量并写回」，它断言了菜单项存在、弹层字段、预填值、写回值和成功提示——覆盖范围更全。所以把无 mock 的那个用例并入了有 mock 的版本，不再保留一份注定失败的重复。

## 两个排查弯路

**增量编译缓存陈旧。** `flutter test` 报 `lib/replace_rules/legado_regex.dart:367` 的 `$` 语法错误，但 `flutter analyze` 对该文件报 `No issues found`。原行是 `r'\^$.*+?()[]{}|'`，raw string 里的 `$` 没有特殊含义。重跑一次测试即恢复，改动本身没问题。

**并行跑 analyze 和 test。** 两边的输出串在一起，出现 35 条不存在的告警（包括一个假的 `onLongPress` 未定义 error）。之后改成串行：先 analyze，再 test。

