# 书籍打开与列表滚动性能优化实施计划

**目标：** 减少书架、发现打开书籍和滚动时的重复加载、目录投影与布局工作。

**实现方式：** 沿用现有页面、封面、路由与列表组件，在各自生命周期内复用结果。网络详情请求立即启动，目录加载与内容落地等待入场完成；普通目录直接复用原章节列表；固定尺寸网格提供准确的行高。

**技术栈：** Flutter、Dart、flutter_test。

1. 封面加载任务按书籍、地址、书源及缓存策略复用；验证父级重建、其他书籍封面变更和当前封面切换。
2. 普通目录避开章节索引和显示章节副本；验证长目录、分卷及 EPUB 导航行为。
3. 详情和直读入口等入场结束后再加载目录；验证快速响应、慢响应、关闭页面及零动画入口。
4. 固定尺寸网格使用固定行高惰性列表；验证滚动到底部时的构建数量、尺寸与布局刷新。
5. 执行针对性回归、静态分析与 Android 编译，记录验证范围。

验收：重复重建沿用封面任务；常规目录沿用原章节；切页期间目录请求等待；固定尺寸网格跳转保持有限构建量；已有阅读入口、目录与布局回归通过。

验证记录：

- `dart analyze lib` 通过。
- `flutter test --no-pub test/book_browsing_performance_test.dart test/metadata_test.dart test/cover_library_test.dart`：23 项通过，覆盖万章目录、三千本宫格及实际宫格尺寸切换。在 `test/book_source_metadata` 目录运行。
- `flutter test --no-pub test/reader_menu_layout_test.dart test/reader_chapter_title_test.dart`：12 项通过；扩大并发回归时竖排菜单用例出现一次计时失败，随后独立重跑通过。
- `reader_opening_test.dart` 中两项原有扉页用例在去除本次优化的基线副本中同样失败；当前工作区的阅读默认模式正有配套调整，已保留相关改动。
- `flutter build apk --profile --no-pub --target-platform=android-arm64` 编译通过。原安装应用保持原状，真机帧率前后对比待完成。
