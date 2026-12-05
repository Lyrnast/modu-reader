# 书籍详情页按钮对齐（对标 legado）

基线：`E:\my_code\legado-with-MD3\app\src\main\java\io\legado\app\ui\book\info\BookInfoScreen.kt`
（动作卡 `BookInfoActions`、顶栏 `BookInfoTopBarActions`、菜单 `BookInfoOverflowAction`、删除 `ShelfDeleteSheet.kt`、
菜单枚举 `BookInfoContract.kt:377`）与本仓库 `lib/pages.dart` 的 `DetailPage`。

对齐只看六件事：入口位置、可见条件、状态（默认/加载/失败/复选/冲突）、手势层级（点击/长按）、
确认与反馈、无障碍语义。形态差异（FAB vs Dock、独立目录页 vs 内联展开）保留本仓库做法。

## 一、按钮矩阵

| 按钮 | legado | 本仓库现状 | 入口键 |
| --- | --- | --- | --- |
| 返回 | 顶栏导航 | 同 | — |
| 更多 | 顶栏溢出，含 20 项 | 顶栏单入口，15 项 | `detail-actions` |
| 忙碌态 | 菜单保持可用 | 转圈可点并给提示 | `detail-busy` |
| 主阅读 | FAB「阅读」，label 固定 | Dock 主按钮，label 随状态 | `detail-read-button` |
| 书架 | 三态 + 长按分组 + 已入架走删除 sheet | 三态 + 长按分类 + 已入架走确认 | `detail-shelf-button` |
| 换源 | 主体常驻卡 | 动作行 + 菜单 | `detail-quick-source` |
| 阅读记录 | 主体常驻卡 + sheet | 动作行 + 菜单 + sheet | `detail-quick-read-record` |
| 缓存 | 目录页 / 阅读页 | 动作行 + 菜单 + 卷行 | `detail-quick-cache` |
| 目录 | 跳独立目录页 | 内联展开 + 正倒序 | `detail-catalogue-toggle` |
| 备注 | 独立可点 GlassCard | 独立可点卡，弹层编辑 | `detail-remark` |
| 分享 | 顶栏常显 + 书源回调 | 顶栏独立图标按钮，系统分享失败回落剪贴板 | `detail-share-button` |
| 置顶 | 菜单 `Top` | 菜单项，带选中态 | `detail-pin` |
| 回到顶部 | 菜单 `Top` | 菜单项 | `detail-to-top` |
| 复制目录链接 | 菜单 `CopyTocUrl` | 菜单项 | — |
| 设置书源变量 | 菜单 `SetSourceVariable` + 编辑器 | 菜单项 + 变量弹层，读写原生引擎同一份存储 | `detail-source-variable` |
| 设置书籍变量 | 菜单 `SetBookVariable` + 编辑器 | 菜单项 + 变量弹层，对应 `book.getVariable("custom")` | `detail-book-variable` |
| 卷缓存 | 目录行缓存状态 + 下载 | 卷行下载/停止按钮 | `detail-volume-cache-*` |

## 二、本次已对齐

1. **已入架不再直接移出**：先问是否保留缓存，再 `confirmNovelAction` 二次确认；移除后给「撤销」，
   状态回滚依赖 `state.shelfRevision`。对应 legado `ShelfDeleteSheet` 的确认语义，弹层与文案遵循 `AGENTS.md`。
2. **书架按钮三态**：未入架（bookmark）/ 已入架（bookmark_fill）/ 存同名副本（shuffle + `加入书架（已有副本）`），
   副本判定为同书名同作者、非本地书、不同 id。
3. **加入后的两段引导**：「点击移出」→「长按分类」各停 1.4 秒，对应 legado `awaitingShelfAddition` 序列。
4. **长按书架按钮 = 分类**，与 legado「长按卡片进分组」一致；分类仍保留菜单入口。
5. **阅读记录**：新增 `lib/book_read_record_sheet.dart`，按 `ReadingActivityStore.daysForBook` /
   `sessions`（按 bookId 过滤）展示累计时长、活跃天数、最近 40 次会话。
6. **分享书籍**：顶栏独立图标按钮（对齐 legado 的常显分享位），`LocalPlatform.shareText`；缺平台实现时回落剪贴板并提示。
7. **换源入口常驻**：不再因 `isLoading` / `loadError` 从菜单消失；加载中点击给出「稍后再换源」。
8. **菜单补齐**：阅读记录、复制目录链接、置顶（选中态）、回到顶部；
   「编辑书籍信息」收敛为入架/本地书可见（对齐 legado `Edit` 的入架边界）。
9. **备注独立化**：从简介文本的 `备注：…` 拼接中拆出，改为可点卡片 + 专项弹层，保存写 `BookOverride.remark`。
10. **目录卡 `expanded` 语义**：`Semantics(expanded:)`，读屏可播报展开状态。
11. **卷行缓存按钮**：未缓存显示下载、下载中显示转圈并可停止，点击按卷下发 `repository.download`。
12. **失败态文案**：Dock 主按钮在详情加载失败时改为「重试加载详情」，与页面内重试指向同一动作。
13. **回到顶部**：详情页新增 `ScrollController`，菜单项直接驱动。
14. **书源变量 / 书籍变量**：新增原生通道方法 `sourceVariable` / `setSourceVariable` /
    `bookVariable` / `setBookVariable`（`BookSourcePlugin.kt`、`BookSourceEngine.kt`），
    Dart 侧 `BookSourceTransport` 对应四个方法，详情页菜单打开变量弹层：
    帮助文本取书源 `variableComment`，读写与规则里 `source.getVariable()` /
    `book.getVariable("custom")` 共享同一存储，保存后下次请求生效。

## 三、明确不做（需要数据层或与其他约定冲突）

| 项 | 原因 |
| --- | --- |
| 允许更新 / 删除确认开关 / 私密标记 / 禁用阅读记录 | 本仓库没有 `canUpdate`、`deleteAlert`、`private`、`disableReadRecord` 字段，属新增数据功能，不是按钮对齐 |
| 书源自定义按钮 / 书源登录 | 书源回调与登录界面未在本仓库落地 |
| 缓存恢复（orphan recovery） | 依赖 legado 的旧缓存目录结构 |
| 私密封锁态可见性矩阵 | 本仓库没有书籍级私密功能 |
| 简介内嵌按钮/图片（`<useweb>`/`<usehtml>`） | 简介按纯文本渲染，需先补 HTML/JS 简介渲染链路 |
| 章节行单章缓存 | 卷级与整本缓存已覆盖；单章入口在阅读页 |

说明：顶栏「分享」是 `AGENTS.md`「页面级操作只放一个右上角菜单入口」的有意例外——分享是高频只读动作，
按产品要求独立成图标按钮；「编辑」「更多」仍走单一菜单入口，避免顶栏并排三个图标。

## 四、验证

```bash
dart analyze lib
cd test/book_source_metadata
flutter test test/book_detail_buttons_test.dart test/book_browsing_performance_test.dart
```

`test/book_source_metadata/test/book_detail_buttons_test.dart` 覆盖：动作行入口、菜单项存在性、
已入架移出确认、加入后的引导文案时序、阅读记录面板、备注编辑落库。
