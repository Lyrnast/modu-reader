# 卷曲翻页与行内图对齐计划（第四批）

**目标：** 对齐 legado 的两套卷曲翻页（Google 卷曲 / iOS 折页），并实现行内图精确占位。
**原则：** 几何数学必须与 legado 逐行一致；渲染层按 Flutter 的图形能力落地。

---

## 1. 几何数学移植 —— 已完成

### 仿真折页 `PageCurlGeometry`

逐行移植 `legado-with-MD3/app/src/main/java/io/legado/app/feature/reader/core/transition/PageCurlGeometry.kt`（243 行 Kotlin → `lib/reader_page_curl.dart`）。

- `CurlPoint` / `CurlMirror` / `PageCurlFrame` 三个数据结构，字段与语义一一对应。
- `PageCurlGeometry.calculate` 保留原版的：
  - 触点页内收敛到 `.1`、页外保持原值的分叉；
  - `start1.x` 越界时的二次修正（`f1/f2/f3` 递归重构触点）；
  - `dx`/`dy` 的 `.0001`/`.1` 退化保护；
  - `cross` 求交与 `mirror` 的正交反射。
- `ReaderCurlTouchPolicy` 全部策略函数：`settleDurationMillis`（含 `MIN_SETTLE_FRACTION = .25`）、`dragX`/`dragY`、`revealX`、`programmaticX`/`programmaticY`、`cornerY`、`settledX`/`settledY`。
- `ReaderCurlVisualPolicy` 三道阴影色沿用 legado 调轻后的 `0x99111111 / 0x4D111111 / 0x73333333`。

**行为确认**：触点恰好落在页角（如 `inputX=0, inputY=0`）时贝塞尔控制线重合，原版返回 `null`，本实现一致——由调用方保持上一帧。

### Google 卷曲 `GoogleCurlGeometry`

逐行移植 `.../transition/googlecurl/GoogleCurlGeometry.kt`（72 行 → `lib/reader_google_curl.dart`）。

- `exitTravel` 用 48 次二分求解，与原版同样的 `low/high` 更新规则。
- `depth(u, t, a) = a * (sin(π / 0.60 * (u - t)) + 1.1)`。
- 列缓存（`columnU` / `columnPerspective` / `columnX` / `columnBrightness`）保留，亮度用 `round().clamp(0, 255)` 就近量化。
- 半径区间 `0.005–0.3` 越界抛 `ArgumentError`，与 `require` 一致。

## 2. 网格生成 —— 已完成

- `lib/reader_curl_mesh.dart`：`buildGoogleCurlMesh` 把列级投影采样成 `drawVertices` 可用的三角形网格。
  - 顶点用 `Float32List` 存位置与纹理坐标，与原版位图网格的精度一致。
  - 亮度打包成 `Int32List` 的灰阶 ARGB，交给 `BlendMode.modulate` 逐通道乘到纹理上。
- `lib/reader_curl_geometry.dart`：`ReaderCurlGeometry` 输出与 `ReaderPaperGeometry` 同构的 `ReaderPaperMesh`（`positions / uv / normals / indices / outline`），因此**复用阅读器已有的快照卷曲管线**，不需要第二套绘制代码。

## 3. 接到阅读器 —— 已完成

- `ReaderPageEffect` 新增 `googleCurl('Google 卷曲')` 与 `iosCurl('iOS 卷曲')`，附带 `isCurl` 与时长（420 / 460 ms）。设置项自动出现，无需改选择器。
- 抽出 `ReaderTurnSurface` 接口（`size / gap / lift / front / back / frontInk / backInk / sheet`），`ReaderPaperGeometry` 与 `ReaderCurlGeometry` 共同实现。
- `ReaderPaperClock` 增加可变的 `curl`，`geometry()` 按它返回圆柱纸页或卷曲几何，缓存键包含 `curl` 以免切样式后复用旧网格。
- `ReaderPagedView` 在构建 `ReaderSpineTurn` 前按当前效果同步 `_paperClock.curl`，`active` 条件放宽到 `paper || isCurl`。

## iOS 折页完整化

### iOS 折页曲面 —— 已用 legado 的位移场替换

读 `ioscurl` 包时确认了它的结构：整个曲面由**一维位移场**决定，其余几千行是围绕它做 strip 组织、批次排序和阴影分层。所以不需要逐行移植 3000 行，只需要位移场本身。

- 移植 `CurlCurve.kt` + `BinaryMath.fma` → `lib/reader_curl_curve.dart`：`curlSine`（标定奇多项式）、`curlCosineCore`（偶多项式核）、`curlDisplacement`（含 `minimumAngle` 前保持平整、`maximumAngle` 后沿终端斜率延伸的分段）、补偿乘加 `curlFma`。
- `CurlCurveFrame` 按 `CurlProjectionBuilder` 的核心推导参考距离：`startOffset = radius × (π/2 − minAngle)`、`sineCorrection`、`curlStart = near + time × (far − near)`。
- `ReaderCurlGeometry._buildIos` 现在：折缝角度取自 `PageCurlGeometry.degrees`，曲面位移取自 `CurlCurveFrame`——**位置与时机的来源是两个原版模块，弯曲剖面与 legado 一致**，替换了原先「用 `control1.x` 当折缝、线性收拢」的近似。

三道阴影已接上：`ReaderPaperPainter` 在卷曲轮廓下用 `backShadow` 画折页投下的模糊阴影、`frontShadow` 画弯曲面的暗化、`folderShadow` 画折缝一线（`1 − |normal| > .82` 的顶点）。圆柱纸页仍走原来的纯黑暗化，两种轮廓互不影响。

Google 卷曲没有这类问题——它的投影本身就是逐列解析解，采样即精确。

## 4. 行内图精确占位 —— 已完成

图片不再一律拆成独立段落：出现在段落中间时改为嵌进文字流，与正文共享同一套换行、行高、锚点和分页。

### 数据层

- `ReaderInlineImage{offset, url, width, height}`：段内偏移 + 地址 + 可选逻辑尺寸。序列化校验严格（负偏移、空 URL 直接拒绝；越界尺寸只丢字段不丢整条记录）。
- `ReaderRichParagraph.inlineImages` 与 `ruby`/`references`/`emphasis` 同级，参与 `toJson`/`fromJson`/`slice`；`slice` 会重映射偏移并丢弃切片外的图。
- `readerInlineImagePlaceholder = '\uFFFC'`：段落正文里占位的对象替换字符。

### 解析

- `EpubRichText.inlineImage(url, width, height)`：写入 U+FFFC 并记录偏移，不打断当前段落。
- `local_books.dart` 的 `img` 分支：`preserveRichText && richLayoutLevel >= 2 && rich.isNotEmpty` 时走行内图，否则维持原来的独立段落。
- `_inlineImagePixels` 只接受绝对像素（`Npx`）；百分比与 em 依赖排版宽度/字号，留给测量层折算，避免导入时写死布局。

### 测量

- `reader_text.dart`：`readerInlineImageSize` 是**唯一**的尺寸来源——有宽高用宽高，只有宽度按 3:4 推高度，都没有按 `字号 × 1.5`。排版与渲染都调它，保证两边一致。
- `readerIndentDimensions(indent, font, images)`：占位列表顺序是「缩进 → 按段落顺序的每张图」。
- `reader_pagination.dart` 把 `format.inlineImageSizes(font)` 传给 `ParagraphBuilder`，并在 `spans(text, fontSize: font)` 里生成同样的 `WidgetSpan`。

### 渲染

- `ReaderRichParagraph.spans(text, {image, fontSize})`：按 `inlineImages` 把正文切成「文字 + 图片 + 文字」，图片用 `WidgetSpan(alignment: middle)`。
- `reader_find.dart` 的 `ReaderHighlightText` 在无标记和有标记两条路径上都传 `fontSize: imageFont` 与图片 builder；`imageFont` 经 `MediaQuery.textScalerOf` 缩放——分页那边用的也是缩放后的字号，两边必须对齐，否则占位与图片会错位。
- 图片本体复用 `ReaderIllustration`，尺寸由 placeholder 约束，不额外引入绘制代码。

### 竖排 —— 已支持

竖排不走 `ParagraphBuilder` 的 placeholder 通道，改为在逐字测量里单独处理：竖排测量遇到 `\uFFFC` 时把这一格的 advance 设成图片高度（同一份 `readerInlineImageSize` 推导，与横排一致），`ReaderEmbeddedVertical` 按 `glyph.rect` 用 `FittedBox(BoxFit.contain)` 把图绘在该格内——不拉伸、不越列。

## 验证

- `test/book_source_metadata` 全量 **471 passed / 4 skipped**。
- 新增测试：
  - `reader_page_curl_test.dart`（22 项）——折页几何、触点策略、收尾时长、阴影色、几何自洽；
  - `reader_google_curl_test.dart`（14 项）——构造校验、行程、投影、列缓存、亮度；
  - `reader_curl_mesh_test.dart`（9 项）——顶点规模、索引范围、纹理坐标、亮度；
  - `reader_curl_geometry_test.dart`（8 项）——两种卷曲的网格规模、lift 弧线、有限性、镜像关系、gap；
  - `reader_inline_image_test.dart`（13 项）——行内图模型、段落序列化、切片偏移；
  - `reader_inline_image_layout_test.dart`（13 项）——尺寸推导、placeholder 列表、span 切分。
- `flutter analyze`：`lib/` 无新增告警。

---

# 修复：两种卷曲翻页的实际问题

用户反馈 iOS / Google 卷曲有问题。诊断后确认不是"效果不够好"，而是**几何和绘制都错了**。

## 诊断结果

写了一个探针把两种卷曲在 `progress = 0 / 0.05 / 0.5 / 0.95 / 1` 时的网格边界打出来：

| 样式 | 进度 | 修复前 |
| --- | --- | --- |
| ios | 0 | **EMPTY**（整页消失） |
| ios | 0.5 | y 只到 `[210.9, 800]`，只有下半页 |
| ios | 0.95 | y 到 `[698.3, **1573**]`，超出页高近一倍 |
| ios | 1 | **EMPTY** |
| google | 0.5 | back 面在 `[218, 512.8]`，整块跑到页面右外侧 |

## 根因与修复

### 1. iOS 折页用错了模型

原实现把 `CurlCurveFrame`（legado `ioscurl` 的一维位移场）作用到**整页每个顶点**。那个位移场描述的是"整页像纸一样连续卷起"，而 `PageCurlGeometry` 描述的是"折起一个角"——两个模型混用，远处顶点被推到页外。

改为折角模型：`PageCurlGeometry` 已经给出折缝的三个控制点，`mirror` 字段就是关于折缝的反射矩阵。现在只对**折缝一侧**的顶点应用 mirror，另一侧保持平整，这正是折角的形状。

`CurlCurveFrame` 与它的 17 项测试保留下来，但当前不再被几何模块引用——它对应的是连续卷曲模型，留给以后做真正的三维卷曲。

### 2. 两端进度产出空网格

`PageCurlGeometry.calculate` 在触点落在页右/左边缘时返回 `null`（贝塞尔控制线重合），而卷曲恰好把触点从左边缘扫到右边缘，所以 `progress = 0` 和 `1` 都拿到空网格 → 整页消失。

修复：两端（`progress <= .001` 或 `>= .999`）直接产出整页平整网格。

### 3. 背面网格跑到页外

`_mirrored` 用 `size.width - x` 做页面中线镜像。对连续卷曲那是"背面"，但对折角和波形，镜像结果落在页面左右外侧（Google 的 back 到 `[218, 512.8]`），还会被当成遮挡区。

修复：两种卷曲的 `back` 一律置空。卷起后露出的部分本来就该显示**下层页面**，不该再画一层当前页的镜像。

### 4. 遮罩与绘制没有和页面矩形求交

- `paint` 里的遮挡路径直接拿 `geometry.sheet`，而卷曲轮廓会伸出页面（Google 到 `x = -330`，iOS 到 `y = -809`），`全页 − 轮廓` 的差集算不准。
- `paintSnapshot` 里 clipping 到 `front.outline` 也是同一个问题，会把折起部分画到页边外。

修复：两处都先和页面矩形求交。

### 5. 卷起后重复画当前页

`paint` 原来在出页时用 `geometry.back.outline` 当遮挡区。back 置空后遮挡区为空，于是把当前页原文整页画了一遍——卷起露出的地方又看到当前页。

修复：卷曲轮廓非空时，遮挡区用 `geometry.sheet`，让未覆盖的区域露出下层。圆柱纸页保持原逻辑（它要靠背面透出正面内容的镜像）。

### 6. 阴影路径被变换两次

`canvas.drawPath(_path(obstruction, size).shift(...))` —— `obstruction` 已经是变换并裁剪过的路径，再过一次 `_path` 会二次变换。改为直接 `.shift(...)`。

## 验证

- `reader_curl_geometry_test.dart` 从 8 项增加到 9 项：删掉「背面是正面的水平镜像」（逻辑已移除），新增「卷曲没有背面网格」「起手保持整页」「收尾时 iOS 回整页而 Google 已卷出屏」。
- 新增 `reader_curl_render_test.dart`（7 项）：两种卷曲在出页、进页、起止两端渲染都不抛异常，切回圆柱纸页也正常。
- `test/book_source_metadata` 全量 **521 passed / 4 skipped**。
- `flutter analyze`：`lib/` 维持 7 条既有告警。

## 仍需真机确认

测试只能证明"网格正确 + 绘制不崩"。**观感**（卷曲的流畅度、阴影位置、快速滑动时是否掉帧）必须在真机上看。如果观感仍不对，最可能的两处是：

1. 阴影偏移 `_sign * lift * 3` 是给圆柱纸页调的，对卷曲的折缝位置不准；
2. 折页的明暗只用了统一法线系数，三道阴影（`backShadow` / `frontShadow` / `folderShadow`）还没有按折缝位置分层。
## Google 波形：对照原版渲染器再修五处

读了 `app\src\main\java\io\legado\app\feature\reader\platform\googlecurl\GoogleCurlRenderer.kt`，发现几何本身没问题（`GoogleCurlGeometry` 逐行一致），但**用法**差得远。

### 1. 缺了背景页

原版是两页模型：

```kotlin
canvas.drawBitmap(background, null, pageRect, texture)      // 下一页垫底
canvas.drawRect(edge, 0f, edge + shadowWidth, height, shadow) // 纸影
canvas.drawBitmapMesh(sheet, columns, rows, vertices, 0, colors, 0, texture) // 变形的当前页
```

`sheet` 是当前页，`background` 是下一页。我只有一层快照，出页时又把当前页原文画了一遍，等于把背景盖掉了。

修：出页那一层只画变形的纸面和阴影，背景交给进页那一层原样绘制（`if (config.curl == null || !moving) painter(...)`）。

### 2. 方向判反了

原版按方向换 sheet 和 background：

```kotlin
val forward = direction == ReaderTurnDirection.NEXT
val sheet = if (forward) current else target
wave.update(if (forward) p else 1f - p)
```

前进时被卷的是当前页，**后退时被卷的是上一页**。而 `moving` 原来只看进出页（`!incoming`），后退方向完全错。

修：卷曲时 `moving = fromRight ? !incoming : incoming`。

### 3. 振幅比原版大一半

`googleRadiusFraction` 原来是 `.12`，原版渲染器写死 `.08f`。振幅 = 半径 × 2.25，所以 `.12` 得到 0.27 而原版是 0.18——波形夸张了 50%。改为 `.08`。

### 4. 网格行数太少

原来 `rows = 8`，800px 高的页面每行 100px，透视变形被切成明显折线。原版是 64×48。改为 `48 × 32`（列保持 48，行提到 32，兼顾顶点数与平滑度）。

### 5. 纸影算法不对

原版的阴影是从波形右缘往右的**定宽渐变条**，透明度随可见纸宽衰减：

```kotlin
val alpha = (255 * .25f * (edge / width).coerceIn(0f, 1f)).toInt()
shadow.shader = LinearGradient(edge, 0f, edge + shadowWidth, 0f, argb(alpha,0,0,0), TRANSPARENT, CLAMP)
```

我原来套的是圆柱纸页的外扩模糊阴影。改为宽度 22 的线性渐变（Flutter 逻辑像素即 dp，不再乘快照缩放比）。

## 验证

- `reader_curl_geometry_test.dart` 增到 11 项：新增「波形参数对齐原版渲染器」（半径 .08、峰值 .18、行数下限）、「波形随行程推进而变窄」。
- `reader_curl_render_test.dart` 7 项不变，两种卷曲出页/进页/两端都不抛异常。
- 全量 **527 passed / 4 skipped**，`lib/` 维持 7 条既有告警。

## 仍要真机看的

原版用 `drawBitmapMesh` 的 `colors` 参数做逐顶点**乘法**着色；Flutter 这边是 `drawVertices` + `BlendMode.modulate` 贴纹理，再把列亮度转成法线交给 `_paintFace` 二次压暗。两条路径的暗化曲线不完全等价（原版最暗约 13%，这边按 `shadeFor` 的 18% 上限走），所以**明暗的观感仍可能偏一点**。要精确对齐，得把 `_paintFace` 的 `colors` 换成直接用 `brightness/255` 的灰度 modulate。
---

# 决定：移除两种卷曲翻页

修了两轮之后（折角模型重做、波形对齐原版渲染器），用户决定去掉这两种效果。执行以下清理：

## 代码

**删除的模块**

- `lib/reader_page_curl.dart`（`PageCurlGeometry`，折角控制点）
- `lib/reader_google_curl.dart`（`GoogleCurlGeometry`，波形投影）
- `lib/reader_curl_curve.dart`（`CurlCurveFrame`，位移场）
- `lib/reader_curl_mesh.dart`（网格构建与 `paintGoogleCurl`）
- `lib/reader_curl_geometry.dart`（`ReaderCurlGeometry`、`ReaderCurlStyle`、`ReaderCurlVisualPolicy`）

**回退的改动**

- `ReaderPageEffect` 去掉 `googleCurl` / `iosCurl` 两个枚举值与它们的时长，`isCurl` 一并移除。
- `ReaderPaperClock` 回到只持有一个 `Animation<double>`；`geometry()` 只产出 `ReaderPaperGeometry`，缓存键回到 `(size, gap)`。（为卷曲加的 `curl` / `_cachedCurl` 都去掉了。）
- `ReaderSpineTurn` 去掉 `curl` 参数。
- `ReaderPaperPainter` 的 `moving`、`paint`、`paintSnapshot`、`_paintFace` 全部恢复为圆柱纸页的原始逻辑：遮挡区用 `front.outline − back.outline`，阴影是外扩模糊，`shadeFor` 恒为纯黑。
- `reader_paged_view.dart` 去掉 `curl` 的同步与 `isCurl` 判断，`active` 只认 `ReaderPageEffect.paper`。
- `reader_paper_geometry.dart` 去掉 `ReaderTurnSurface` 接口（curl 是它第二个实现，现在只剩圆柱纸页一个），连同 `ReaderPaperGeometry` 上的 `@override`。

**删除的测试**（6 个文件，共 80 项）

`reader_page_curl_test`、`reader_google_curl_test`、`reader_curl_mesh_test`、`reader_curl_geometry_test`、`reader_curl_curve_test`、`reader_curl_render_test`。

`tools/public-source-files.txt` 同步移除 5 个模块。

## 验证

- `test/book_source_metadata` 全量 **447 passed / 4 skipped**（从 527 减少 80 项，正好是被删的卷曲测试）。
- `flutter analyze`：`lib/` 维持 7 条既有告警，无新增。

## 保留的结论

文档上面两节（折角模型重做、波形对齐原版渲染器）留着，记录的不是"要做回来"，而是两个可复用的判断：

1. **`PageCurlGeometry` 与 `CurlCurveFrame` 是两套模型**——一个是折角（折缝反射），一个是连续卷曲（一维位移场）。混用会让顶点飞到页外。
2. **Google 卷曲是两页模型**——`drawBitmapMesh` 之前要先画背景页，单层快照做不出这个效果。