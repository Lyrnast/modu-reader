# 书架分组（分类）向 legado 对齐的差异与改法

参考对象：`E:\my_code\legado-with-MD3`（下文省略为 legado）。

**结论一句话：** 我们的分类已经覆盖了 legado `BookGroup` 的「名称 / 顺序 / 显示 / 封面 / 默认排序」五项数据，
缺的是**分组作为一等视图（Tab）**和**分组编辑面板的形态**；legado 的 `enableRefresh`、`isPrivate`、
`bookSort=手动排序` 属于我们目前没有的业务前提，不建议硬抄。

---

## 1. 现状对照

### 1.1 分组呈现方式

legado `ui/main/bookshelf/BookshelfConfigSheet.kt:86` 的 `bookGroupStyle` 有三档（`res/values/arrays.xml` → `group_style`）：

| legado 档位 | 行为 | 本项目 |
| --- | --- | --- |
| `0` Tab | 顶部横向分组 Tab，`BookshelfScreen.kt:637` 渲染 `AppTabRow`，Tab 上可显示书目数 | 无 |
| `1` 隐藏 Tab | 分组名显示在标题栏，点击切换（`BookshelfViewModel.kt:1054`） | **等价实现**：`library_toolbar.dart` 的分类按钮 + `book_categories.dart` 弹层 |
| `2` 文件夹 | 根目录是分组卡片墙（组封面拼图），点进去才看该组书目 | 无 |

也就是说：**我们当前 = legado 的「隐藏 Tab」模式**，差的不是数据，而是另外两种呈现。

### 1.2 数据字段

| 字段 | legado `data/entities/BookGroup.kt` | 本项目 `lib/local_library_preferences.dart` |
| --- | --- | --- |
| 标识 | `groupId: Long`，内置为负数（`IdAll=-1`、`IdRoot=-100`、`IdLocal=-2`…） | 字符串 id：`_all` / `_unfiled` / `_reading:*` / `g<base36>-<rand>` |
| 名称 | `groupName: String`（无长度限制） | `name`，1–30 字且禁止重名（`addGroup` L802） |
| 顺序 | `order: Int`，拖动结束即写库（`GroupManageSheet.kt:123-130`） | `_groupOrder` + `groupOrderAt`（`setCategoryOrder` L879） |
| 显示 | `show: Boolean` | `show`（`setGroupVisible` L895） |
| 封面 | `cover: String?`，**本地文件路径**（`GroupEditSheet.kt:121-140` 选图后拷进 `externalFiles/covers/`） | `cover`，**仅 http(s) 地址**（`setCategoryCover` L914） |
| 默认排序 | `bookSort: Int`，`-1` 表示跟随书架（`domain/model/LocalBookshelfSort.kt:8`） | `sort: BookShelfContentSort?`，`null` 跟随（`setCategorySort` L929） |
| 组内刷新 | `enableRefresh: Boolean`（下拉刷新是否刷新该组目录） | 无（本项目没有书架批量刷新流程） |
| 私密 | `isPrivate: Boolean`（需本地密码验证，`private_group_desc`） | 无 |
| 书籍归属 | `Book.group: Long` 是 **groupId 位掩码 → 一本书可属多组** | `_assignments[bookId].group` **单值** |

`bookSort` 可选值共有 8 档（`res/values/arrays.xml` → `book_sort`：默认 / 最近列表 / 更新时间 / 书名 /
手动排序 / 综合 / 作者 / 本地文件大小）；我们只有 4 档（`lib/book_shelf_content_preferences.dart:4`：
`original / recentRead / recentAdded / title`）。

### 1.3 管理页与编辑面板

legado `ui/main/bookshelf/GroupManageSheet.kt`：

- 网格卡片（`GridCells.Adaptive(160.dp)`），长按拖动排序，**行尾直接是 `TinySwitch`** 切 `show`（L367）。
- 点标题进入 `GroupEditContent`（`ui/book/group/GroupEditSheet.kt`），**一个面板装完**：封面预览（点击选图）、
  分组名、排序下拉、允许下拉刷新、私密开关、标签匹配规则；头部槽位放「删除」+「重置封面」。
- 新建分组是右上角 `+` 的菜单：新建分组 / AI 自动分组 / 新建标签分组规则 / 同步标签分组。

本项目 `lib/book_group_manager_page.dart`：

- 列表行点按 = 重命名（自定义分类），启用/停用、封面、默认排序、删除全在 `CompactRowMenuButton` 菜单里（L151-220）。
- 封面/排序各自弹一层 `showJellySheet`（L223、L263），编辑被拆成 4 个入口。
- 顶栏 `+` 只有「新建分类」（L131-149）。

---

## 2. 可以对齐的项（按性价比排序）

### P0-a 合并成一份「分类编辑」面板

把 `_rename` / `_editCover` / `_editSort` / `toggle` 四段合成一个 `BookCategoryEditSheet`：

- 内容：名称输入（`CupertinoTextField`）、封面缩略图（点击换封面）、「默认排序」下拉（跟随书架 + 4 档）、
  「在书架中显示」开关；自定义分类才有删除，放在面板头部菜单。
- 内置分类进去只保留「显示」开关（对齐 legado 对内置分组只给 show 的行为）。
- 入口：行点按 → `_openEditor(id)`；菜单只剩「新建分类」。
- 好处：现在改一个分类的名字、封面、排序要开三次弹层，legado 是一次。

### P0-b 行尾用开关，而不是菜单项

`book_group_manager_page.dart:419-431` 的行尾换成 `Switch`（`enabled = isCategoryEnabled(id)`），
直接调 `setGroupVisible` / `setBuiltinEnabled`；`_openGroupMenu` 里的 toggle 项删掉。
对齐 `GroupManageSheet.kt:367` 的 `TinySwitch`，也让「停用了哪些分类」一眼可见。

### P0-c 分类选择器显示书目数

`book_categories.dart:30-38`（`showBookCategories`）与 `chooseBookCategory`（L78）目前只有名称；
legado 的 Tab / 分组卡片都带数量（`showBookCount` 默认开）。数量已经在管理页算好了
（`countShelfCategories(ids, state, bookOf:)`，见 `pages.dart:2157`），把同一份计数传进这两个弹层即可：
条目文案 `名称 · N 本`。注意 `all` 用总数，`_unfiled` 用未分类数。

### P0-d 「隐藏空分类」偏好

legado `hideEmptyGroups` 默认 `true`（`BookshelfSettings.kt`），空分组不进 Tab。
我们始终列出 0 本分类。加一个 `LocalLibraryPreferences` 偏好（键 `hideEmptyCategories.v1`）：

- 只影响 `enabledCategories` 的展示侧（分类弹层、筛选下拉），管理页仍然全量显示（否则没法重新启用）。
- 默认关，避免用户以为分类丢了；在「书架设置 → 显示与筛选」里给开关。

### P1-a 分类封面支持本机图片 + 默认拼图

现在只吃 URL，且 `Image.network` 无缓存（`book_group_manager_page.dart:380`）。
legado 是选图后拷进应用目录（`GroupEditSheet.kt:121-140`），没设封面时用组内前 4 本书封面拼
（`BookItem.kt:379 BookGroupCover`，`bookshelfGroupCoverCount` 默认 4）。

我们已有等价设施，直接复用，不必新写存储：

- 选图 → `PersonalCovers.shared.save(bytes)` 得到 key（`lib/personal_covers.dart:44`），
  存 `cover = 'wenku-cover:<key>'`；渲染走既有的 `novelCoverUrl` 同款前缀判断（`lib/cover_images.dart:35`）。
- `categoryCover(id)` 保持「字符串或空」的契约不变，只是新允许 `wenku-cover:` 前缀；
  `validateOrganization` 里把长度校验保留，前缀白名单加上 `wenku-cover:`。
- 没设封面时，用该分类前 4 本书的封面在管理页行首拼一张（或干脆显示分类首字），这对齐 legado 的观感。

### P1-b 书架「移动到分类」入口补齐

- 详情页已经有「书架按钮长按 → 选分类」（`pages.dart:6728`），但**书架卡片/列表行没有**。
- 本地书批量页有「移动分类」（`local_book_batch_page.dart:145-178`，走 `assignMany`）。
- 对齐 legado 的 `move_to_group` / `add_to_group` / `remove_group` 三个动作：书架多选后加「移动到分类」，
  单本就加到行菜单里；都复用 `assignMany`，不需要新的写路径。
- 注意语义差异：legado 的「加入分组」是多组叠加，我们是单分类覆盖，文案应统一用「移动到分类」，
  不要出现「加入」。

### P1-c 分类 Tab 栏（可选）

若要补 legado 的 style 0：在 `library_toolbar.dart` 的分类按钮下方加一条横向 `Tab`（`enabledCategories`，
带书目数），选中即 `select(id, shelf: true)`；「隐藏 Tab」保持默认。这条纯 UI，不动数据，
但要遵守 AGENTS.md 的 `ArchiveSection` / `GlassMenuAnchor` 约定，且要处理顶部两区（立体书架 + 下方列表）的
`followCollection` 语义（`pages.dart:2742`）。

### P2 模型级（成本高，先记账）

1. **一本书多分组**：`_assignments` 从单值改列表，`matchesCategory`、`countShelfCategories`、
   同步记录 `validateOrganization`、备份导入全要改；收益主要是 legado 备份互导保真。暂不做。
2. **标签规则自动分组**：legado 用 `TagGroupRule(pattern → groupName)` + `applyTagGroupRules`
   （`help/book/BookExtensions.kt`）按标签正则批量归组。我们的标签已经在 `BookOverrides.tagsOf`，
   已有 `_tag:` 动态分类（`local_library_preferences.dart:97`），升级路径是「规则列表 → 一键 assign」，
   而不是新建动态分类。
3. **导入 legado 备份里的 `bookGroup.json`**：`lib/legado_backup_import.dart:53` 现在明确写着「暂不导入」。
   便宜的半步是只导骨架——分类名、顺序、显示、`bookSort`（映射到我们的 4 档），封面路径丢弃
   （别的设备路径无效），书籍归属等书目导入可用之后再说。

---

## 3. 不建议对齐

| 项 | 原因 |
| --- | --- |
| `enableRefresh` | 本项目没有「分组参与批量刷新目录」的流程，加了就是死开关（上一轮 M1 已定此口径） |
| `isPrivate` 私密分组 | 需要本地密码 + 可见性模型，且与「书架没有隐私分区」的产品口径冲突 |
| `bookSort = 手动排序` | 依赖组内拖拽重排，书架三种布局下成本过高（上一轮已推迟） |
| `IdError / IdAudio / IdManga / IdVideo` 虚拟分组 | 非文字书 / 无批量刷新的场景，属于 legado 自有业务 |
| AI 自动分组 | 需要模型接入与方案采纳 UI，收益不确定 |

---

## 4. 建议落地顺序

1. **P0 一轮**：编辑面板合并 + 行尾开关 + 选择器数量 + 隐藏空分类。改动集中在
   `book_group_manager_page.dart`、`book_categories.dart`、`local_library_preferences.dart`，
   不动数据结构，风险最低。
2. **P1-a**：封面本机图（`PersonalCovers` 复用）+ 默认拼图。
3. **P1-b**：书架移动分类入口。
4. **P1-c / P2** 视需要再排。

### 验证点（分类属性相关）

- `test/book_source_metadata/test/book_group_manager_test.dart`、`book_group_manager_interactions_test.dart`：
  现有行菜单断言要跟着改成「编辑面板 + 开关」。
- `category_attributes_test.dart`：封面值域扩展后补 `wenku-cover:` 用例与非法前缀拒绝。
- `local_library_categories_test.dart`：`hideEmptyCategories` 开关下的 `enabledCategories` 快照。
- `flutter analyze`：`lib/` 不新增告警。

## 5. 分组内书籍的批量管理

### 5.1 legado 的结构：三层

**第一层 选择态**（`ui/main/bookshelf/BookshelfViewModel.kt:1111-1148`）
- 长按书籍或顶栏进入 `isEditMode`；进入、退出、切分组、进搜索、进出文件夹**都会 `clearSelection()`**（`:1078`、`:1097`、`:1120`、`:1125`、`:1153`）。
- 「全选可见」取的是 `uiState.items`（`:1133`），也就是**当前分组 + 当前搜索过滤后的书**；「反选」同源（`:1137`）。
- 选中态在 TopBar 副标题显示「已选 N / 共 M」，底栏是 `SelectionBottomBar`（`BookshelfScreen.kt:1483-1541`）。

**第二层 动作集**（`BookshelfScreen.kt:1496-1527`）
| 动作 | 入口 | 语义 |
| --- | --- | --- |
| 下载 / 缓存 | `BatchDownloadConfirmDialog` → `DownloadBooks` | 可勾「全部章节」（`ViewModel:1198`） |
| 移动到分组 | `GroupSelectSheet` → `MoveBooksToGroup` | 只列自定义分组 `groupId > 0`（`:1616`） |
| 删除选中 | `DeleteBooksConfirmDialog` → `DeleteBooks(deleteOriginal)` | 有本地书时才出现「删除源文件」勾选（`:1737-1757`） |
| 系列收纳 / 移出系列 | `SeriesCreate` / `RemoveBooksFromSeries` | 选中 ≥2 本才给收纳 |
| 标记私密 | `SetBooksPrivate` | 有本地密码才出现 |
| 全选 / 反选 / 取消选择 | 底栏 | 后两者是 `SelectionBottomBar` 固定位 |

**第三层 选择集回写**：`deleteBooks` 成功后把已删的 url 从选中集合剔掉（`:1221-1226`），避免下一次批量操作带上幽灵条目。

### 5.2 我们的现状

- **书架没有选择态**：`pages.dart` 的书架只有单本操作；批量能力分散在两个独立页面：
  `local_book_batch_page.dart`（仅本地书：移动分类 / 批量标签备注 / 移除）、
  `lib/book_sources/batch_change_source_page.dart`（批量换源，自带勾选与全选）。
- **可复用的写路径**：
  - 批量归组：`LocalLibraryPreferences.assignMany`（`local_library_preferences.dart:977`），一次写一条记录。
  - 逐本移出：`LibraryState.setShelfMembership`（`library_state.dart:2663`），走 `_queuePositionWrite` 串行；
    已有批量循环先例 `local_series_actions.dart:137`。
  - 清缓存：`OfflineCache.removeBook(id)`（`offline_cache.dart:450`），**只有单本**，全量 `clear()`。
  - 当前分组可见集：`bookshelfIds(state, offline, filterSource:, filterCategory:)`（`pages.dart:2145` 已在用），
    `filterCategory: true` 即「当前分类里的书」。
- **三个真实缺口**：
  1. 无编辑态与选择模型；
  2. `setShelfMembership` 逐本写 → 批量移出 100 本会触发 100 次落盘 + 100 次通知；
  3. `OfflineCache` 没有批量删除接口。

### 5.3 对齐方案

**P0 编辑态骨架（对齐 legado 第一层）**

- 新增 `lib/shelf_selection.dart`：`Set<int> selected`、`enter/exit`、`selectAll(ids)`、`invert(ids)`、`clear()`；
  分类切换、搜索变化、视图切换、退出编辑态全部 `clear()`（照抄 legado 的清理点）。
- 入口：书架顶栏 `GlassMenuAnchor` 菜单加「多选」（`pages.dart:2144` 一带的 openCategories 同级）；
  书籍卡片/行 `onLongPress` 进编辑态并选中该本（长按现在没有归类动作，正好空出来）。
  （**实际落地**：顶栏改成了「显示与筛选」弹层里的「整理书目（多选）」按钮 + 长按，两处入口即可覆盖
  合并书库与纯收藏两种头部形态。）
- 选中视觉：`ContentPanel` 描边高亮 + 右上角勾；`archive_icons.dart:71` 的 `selected` 语义可直接用。
- 底栏：玻璃操作条，「已选 N 本」+ 全选可见 / 反选 / 取消，右侧主按钮是动作菜单（`GlassMenuAnchor`）。
- **作用域必须先定**：我们是「立体书架 + 下方列表」两区，legado 只有一个 pager。
  建议默认**只作用于下方列表**（编辑态时收起上区），文案写「仅下方列表」；这样 `bookshelfIds(... filterCategory: true)` 就是
  「已选全集」的来源，不需要跨区合并逻辑。

**P0 动作（复用现有写路径，不新造业务）**

| 动作 | 实现 |
| --- | --- |
| 移动到分类 | `organization.assignMany(ids, group)`；弹层复用 `chooseBookCategory(bookIds: ids)` |
| 移出书架 | 新增 `LibraryState.removeShelfIds(ids)`（原计划的 `setShelfMembershipMany`）：一次组装 `_shelf`、一次快照、一次通知；确认弹层沿用三选一（保留缓存 / 移出并清缓存 / 只清缓存）文案 |
| 只清除缓存 | 新增 `OfflineCache.removeBooks(Iterable<int>)`，内部复用 `removeBook` 的删除逻辑，最后只 `_changed()` 一次 |
| 批量换源 | 直接把选中集交给现有 `BatchChangeSourcePage`（它已自带勾选/全选，进入时预填选中） |

**P1**

- 批量标签与备注：把 `local_book_batch_page.dart:249` 的 `_editTags` 抽成 `showBookTagsSheet(context, ids, ...)`，两处共用；
  之后 `local_book_batch_page` 可以整体退化成「编辑态的本地书预设」。
- 批量缓存（legado 的 `DownloadBooks`）：我们的 `repository.download` 是单本单次，需要队列 + 进度 + 取消；
  成本明显高于其它项，建议放到最后或只做「按分类一键清缓存」。
- 系列收纳：若 `local_series_editor.dart` 的系列概念可泛化，再把「收纳为系列 / 移出系列」挂进底栏。

**P2 / 不做**

- 「删除并删源文件」：我们的本地书删除走 `LocalBookRemoval` 的整文件流程，批量删源文件风险高，先只做书架移出。
- 分组内「一键全部移出 / 一键全缓存」：误触代价大，legado 也没有。

### 5.4 验证点

- 新增 `shelf_selection_test.dart`：全选可见只含当前分类；切分类/搜索后选择清空；移出后从选择集剔除。
- `library_state` 新增单测：`setShelfMembershipMany` 只落盘一次、通知一次，且失败时整批回滚。
- 交互测试：编辑态进入 → 全选 → 移动分类 → 列表计数与分类计数同步（复用 `book_group_manager_interactions_test.dart` 的 harness）。

---

## 6. 实现记录（P0 已落地）

### 6.1 代码

| 文件 | 改动 |
| --- | --- |
| `lib/shelf_selection.dart`（新增） | 整理态选择模型：`start / enter / toggle / selectAll / invert / clear / exit / intersect`，`intersect` 只读，避免 build 期间反向改状态 |
| `lib/library_state.dart` | 新增 `removeShelfIds(Iterable<int>)`：一次 `_commitLibraryRecords`、一次 `notifyListeners`；只处理收藏书架里的联网书，待匹配书连记录一起清 |
| `lib/offline_cache.dart` | 新增 `removeBooks(Iterable<int>)`：逐本失效 epoch 后一次串行删除，结束时只 `_changed()` 一次 |
| `lib/pages.dart` | `_ShelfPageState` 持有 `ShelfSelection`；`_selectable` 包住行/宫格（长按进入、整理态内点按切换、`AbsorbPointer` 挡住原有点按）；`_selectionChrome` 描边 + 右上勾；`_selectionBar` 底部操作条；`_openSelectionActions` 与四个批量动作；`_selectionScopeChanged` 在切分类时延迟退出整理态；书架设置弹层新增「整理书目（多选）」入口 |

### 6.2 行为

- **作用域**：整理态只作用于下方列表（列表/宫格都算），操作条副标题写明「共 N 本 · 仅下方列表」；上方立体书架不参与。
- **入口**：长按任意书目立即进入并选中该本；顶栏「更多 → 整理书目（多选）」与「显示与筛选 → 整理书目（多选）」只进入整理态、不预选。
- **全选/反选**：按当前分类 + 当前搜索过滤后的可见集计算，与 legado 的 `selectAllVisible` 同义。
- **切分类**：分类改变后退出整理态（帧末执行，避开 build 期通知）。
- **动作**：移动到分类（`assignMany`）、批量换源（进 `BatchChangeSourcePage`）、只清除缓存（三选一里的同一分支）、移出书架（有缓存时仍是「保留缓存 / 移出并清缓存 / 只清缓存」三选一，无缓存时走 `confirmNovelAction`）。
- **本地书**：`isLocalBook` 的书籍不参与批量移出，反馈里写明「N 本本地书未处理」，文件删除仍归本地书库。
- **不做**：批量撤销（单本才有）、批量删源文件、一键全缓存。

### 6.3 验证

- `test/book_source_metadata/test/shelf_selection_test.dart`（6 项）、`shelf_batch_management_test.dart`（4 项，含缓存目录批量删除）、`shelf_selection_interactions_test.dart`（3 项：长按→全选→点选→反选→退出、退出后恢复打开、宫格长按进入）。
- 测试包全量 **460 passed / 4 skipped**；`flutter analyze lib` 仅剩 3 条既有提示（`book_collection_view_options.dart:262`、`pages.dart:6026`、`pages.dart:7042`），本次改动无新增告警。


---

## 7. 第二轮：分类属性与批量能力收口（已落地）

### 7.1 分类管理

| 项 | 实现 |
| --- | --- |
| 编辑面板合并 | 新增 `lib/book_category_edit_sheet.dart`：名称、封面、默认排序、显示开关、保存一次完成；内置分类只有显示开关。`book_group_manager_page.dart` 点行进入面板，菜单只留「编辑分类 / 删除分类」 |
| 行尾开关 | 行尾改为 `AppControls.toggle` 直接切 `show`（自定义）或内置启用状态；内置分类不再有行菜单，对齐 legado `GroupManageSheet.kt:367` 的 `TinySwitch` |
| 选择器计数 | `showBookCategories` / `chooseBookCategory` 支持 `counts`，条目显示「名称 · N 本」；书架调用方传 `countShelfCategories` |
| 隐藏空分类 | `LocalLibraryPreferences.hideEmptyCategories`（主记录持久化）+ `pickerCategories({counts})`：只影响筛选选择器，归档弹层仍列全部分类；书架「显示与筛选」新增开关；当前选中分类始终保留 |
| 本机封面 | `PersonalCovers.urlPrefix/urlOf/keyOf` 统一 `wenku-cover:` 约定（`cover_images.dart` 同步改用）；`setCategoryCover` 只接受 http(s) 或合法本机 key；`CategoryCoverImage` 统一渲染 URL / 本机图片 / 占位图标；编辑器可从相册选图（`BookDocuments.pickImage` + `preparePersonalImage` + `PersonalCovers.save`） |

未做：分组封面「组内前 4 本拼图」（legado `BookGroupCover`），当前未设封面时显示占位图标。

### 7.2 整理态批量动作补充

- **标签与备注**：抽出 `lib/book_tags_sheet.dart` 的 `showBookTagsSheet`，本地书批量页与书架整理态共用；写入仍是逐本 `setBookOverride`，返回成功/失败本数。
- **批量缓存**：整理菜单「缓存全部章节」→ 逐本 `OfflineNovelRepository.download`（串行队列），操作条副标题实时显示「缓存 x/y 本 · 最新章节进度」，菜单可「停止缓存（N 本）」，完成/失败/停止都会给出反馈；本地书与已在下缓存中的书自动跳过。
- **备份分组骨架**：`legado_backup_import.dart` 新增 `parseLegadoGroups` / `importLegadoGroups`，读取 `bookGroup.json`（只取 `groupId > 0`），按 `order` 升序建本机分类，映射 `bookSort` 1/2/3 → 最近阅读/最近添加/书名，其余为「跟随书架」；本机文件路径封面丢弃，只保留 http(s)；同名分类跳过。`importLegadoBackup` 新增可选 `organization` 参数，未传时在报告里给出跳过原因。

### 7.3 尚未对齐（仍不做）

- 分组 Tab 栏（`bookGroupStyle = 0`）与文件夹模式：属于呈现层重构，本轮不动。
- 私密分组、一本书多分组（legado 的 group 位掩码）、标签规则自动分组、组内手动排序（`bookSort = 手动`）：分别需要密码模型、多值归属、规则引擎与拖拽重排，超出本轮范围。
- legado 备份 zip 的 UI 入口：引擎已支持分组骨架，但应用里还没有「导入 legado 备份 zip」的页面入口。

### 7.4 验证

- 新增/更新测试：`category_attributes_test.dart`（本机封面 + 隐藏空分类 3 项）、`book_group_manager_interactions_test.dart`（行尾开关、点行编辑、新建分类）、`book_tags_sheet_test.dart`（批量写入 + 留空清空）、`legado_backup_import_test.dart`（分组骨架 2 项）。
- 全量回归：测试包 **468 passed / 4 skipped**；`flutter analyze lib` 仍只有 3 条既有提示（`book_collection_view_options.dart:262`、`pages.dart:6241`、`pages.dart:7257`）。
