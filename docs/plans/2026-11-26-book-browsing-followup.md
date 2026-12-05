# 书籍浏览性能补充优化

**目标：** 减少书架和发现打开书籍、滚动时主线程的目录处理、无关重建与重绘，保持业务行为和视觉效果。

**实现：** 沿用现有模型与组件；普通目录按访问生成条目，普通阅读位置直接映射章节；分卷扫描每章只读取一次；封面仅响应自身选择变化，完成入场后不再响应路由动画，并隔离封面绘制。

**验收与步骤：**

1. 增加万章目录的按需访问、分卷读取次数和位置边界回归，普通目录不再一次分配全部条目；保留 EPUB 导航映射。
2. 增加其他书籍更换封面、已展示封面切页的重建计数回归；修复后无关封面不重建。
3. 为封面设置独立绘制边界，验证动效期间相邻静态内容不重复绘制。
4. 执行相关 Flutter 测试、`dart analyze lib` 与 Android profile 编译；设备性能实测仅在可用且不覆盖用户安装包的条件下进行。

**相关文件：** `lib/catalog.dart`、`lib/cover_arrival.dart`、`lib/app_ui.dart`、`lib/library_state.dart`、`test/book_source_metadata/test/book_browsing_performance_test.dart`。

## 验证结果

- 新回归在修复前复现 4 项失败：读取万章目录长度和定位章节均读取 10000 个章节；已展示封面切页返回重建 3 次；其他书籍换封面导致当前封面重建 1 次。
- 修复后，读取目录长度和普通目录定位均不读取章节；访问首尾目录只读取对应 2 章，并缓存条目；分卷扫描每章只读取一次。已有进度下标仍匹配时，万章书恢复位置只读取 1 章，下标失配时保留按章节 ID 查找。
- 已展示封面切页返回及其他书籍换封面，相关重建次数均为 0；封面绘制边界局部失效时相邻静态内容重绘 0 次。保留 Hero 子节点原来的显式尺寸容器，避免影响封面飞行动画的端点测量。
- 在 `test/book_source_metadata` 运行 `flutter test --no-pub test/book_browsing_performance_test.dart test/metadata_test.dart test/cover_library_test.dart test/reader_chapter_title_test.dart test/reader_menu_layout_test.dart --reporter expanded`：42 项通过，覆盖万章目录、EPUB 分卷、封面替换、被遮挡后恢复、零动画和中途退出入口、三千本宫格及阅读菜单布局。
- `dart analyze lib`、`git diff --check` 均通过。
- `flutter build apk --profile --no-pub --target-platform=android-arm64` 通过，产物 `build/app/outputs/flutter-apk/app-profile.apk`（76.6 MB）。
- 未覆盖设备上现有安装包，尚未进行同一设备的 profile 帧时间前后对比；上述数据是回归测试的访问、构建、绘制计数，不代表实测 FPS。
