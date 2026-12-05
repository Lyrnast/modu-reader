# 书架与书籍管理对齐计划（分类 / 书籍信息 / 批量）

**目标：** 把书架、分类与书籍管理向 `E:\my_code\legado-with-MD3` 对齐，优先补「已有数据但缺入口」的部分，不给文字书场景引入死设定。

**不在范围：** 漫画/音频/视频虚拟分组、私密分组（需新的可见性模型）、整书导出（产品口径为不提供）。

---

## M1 分类属性 —— 已完成

- **模型**：`LocalLibraryPreferences` 的自定义分类新增 `cover`（图片地址，≤2048）与 `sort`（`BookShelfContentSort` 名称）；`show` 原本已有。字段参与 `validateOrganization` 校验、`exportOrganization` 导出与同步记录往返。
- **写作接口**：`setCategoryCover(id, url?)`、`setCategorySort(id, sort?)`，都走 `_organize` 串行队列；内置分类不可设置。
- **书架联动**：`select(value, shelf: true)` 切到带默认排序的分类时套用该排序；未设置的分类保持当前排序，用户在当前分类内改排序不会被覆盖。
- **界面**：分类管理页「分类操作」新增「设置分类封面」「默认排序」；分类行显示封面缩略图，设置了默认排序时在副信息里标出。
- **未做**：legado 的 `enableRefresh`——本项目没有批量刷新目录流程，不引入死开关。

## M2 书籍信息编辑 —— 已完成

- **存储**：新增 `lib/book_overrides.dart`，按书 id 保存 `title / author / summary / remark / tags / readState`，SharedPreferences 键 `bookOverrides.v1`；写坏记录按「无覆盖」处理，不阻断书架。
- **投影**：`LibraryState.cachedNovel` 与 `knownNovels` 统一套用覆盖，书架、详情、搜索拿到的是覆盖后的书名/作者/简介。
- **界面**：书籍详情菜单新增「编辑书籍信息」，可改书名、作者、简介、备注与标签（顿号/逗号分隔，最多 20 个、单个 ≤20 字）；保存后马上刷新书架。
- **备份**：`bookOverrides.v1` 进入 `LibraryBackup`，`_validateRecords` 有专门校验；恢复时本机记录优先，只补空缺。
- **正文地址**：`BookOverride.bookUrl` 只改写 `BookSourceRef.bookUrl`，因此只影响之后的目录刷新与详情重取，已缓存章节不动；只接受 http(s)，留空表示沿用书源地址。
- **未做**：自定义标签进入书架筛选（标签已保存并显示）。

## M3 批量与删除语义 —— 已完成

- **阅读状态手动标记**：`BookOverride.readState`（`read` / `unread`）接入 `hasRead` 与 `finishedReading`，详情页菜单提供「按进度自动 / 标记为已读 / 标记为未读」。
- **删除三选一**：书架移出带缓存的书籍时弹出「移出书架（保留缓存）／移出并清除缓存／只清除缓存（留在书架）」；没有缓存时保持原来的直接移出 + 撤销。本地书仍走 `LocalBookRemoval` 的整文件删除流程。
- **置顶**：`BookOverride.pinned` + `BookOverride.pinOrder`，书架与本地列表排序都先按置顶分组再套当前排序；书架菜单提供「置顶到书架顶部 / 取消置顶」。
- **批量标签与备注**：本地批量页「批量设置标签与备注」一次写入所选书籍的标签与备注；详情页简介下方会显示备注与标签。

## 与 legado 的剩余差异

- `enableRefresh`（分组是否参与自动刷新目录）：本项目没有批量刷新流程，不引入死设定。
- 手动拖动排序：只做了置顶，书架三种布局的拖动重排在当前结构下成本过高，暂不做。
- 自定义标签进入书架筛选：标签已保存并显示，但筛选只覆盖书源自带分类；接入需要新的「按标签建分类」投影。
- 私密分组、整书导出：见首轮评估，属于新模型/产品口径，不在本轮。

## 补充三项（第二轮）

### 标签进入筛选 —— 已完成
- `LocalLibraryPreferences` 新增动态分类 `_tag:<urlencoded 标签>`：`tagCategory` / `categoryTag` 编解码，`nameOf` 显示为「标签 · 名称」，`select(shelf: true)` 接受这类动态分类（和作者分类同一条路径）。
- `bookshelfMatchesCategory` 增加标签分支：按 `BookOverrides.tagsOf(id)` 匹配，分类与阅读状态筛选照常叠加。
- 书架「显示与筛选」弹层顶部新增「按标签筛选」，列出在用标签及书目数，选中即筛，选「全部标签」恢复。

### Legado 格式导出（规则类）—— 引擎完成
- 新增 `lib/legado_backup_export.dart`：`buildLegadoBackup` 汇总四类规则，`LegadoBackupArchive.encode()` 打成 zip，文件名与 Legado `Backup.kt` 一致（`bookSource.json` / `replaceRule.json` / `dictRule.json` / `txtTocRule.json`）。
- 与导入成对：测试里「导入 → 导出 → 再导入」跑通，书名与替换规则都能在第二套库中复原。
- **未做**：写文件入口。现有 `LocalPlatform` 只有文本型 `exportBackup` / `importBackup`，zip 需要原生二进制通道；通道就绪后接一个按钮即可。

### 书签与划线导出 —— 已完成
- 新增 `lib/reading_export.dart`：`exportBookmarksMarkdown` 按「书 → 章节 → 条目」输出 Markdown，章节内按阅读位置排序，压缩空白、跳过空条目，划线无摘录时标注「划线（无摘录）」，时间按录制时区折算成日期。
- 书签页右上角新增菜单「导出全部批注（Markdown）」：先预览，再复制或走系统分享（复用 `LocalPlatform.shareText`）。

## 验证
- `test/book_source_metadata` 全量 **298 passed / 4 skipped**。
- 新增 `category_attributes_test.dart`（9 项）与 `book_overrides_test.dart`（11 项）。
- `flutter analyze`：`lib/` 无新增告警。
