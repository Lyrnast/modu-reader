# RM 2.3.5B3「文件处理方式」对照改造方案

> 目的：回答「能否参考 RM 的实现改本项目」。
> 对照对象：RM 2.3.5B3（`app.zhendong.reamicro`，原生 Kotlin/Compose）↔ 本项目 `E:\my_code\wenku`（Flutter，`wenku8_flutter`）。
> 结论先行：**能参考，但不建议照搬；本项目在文件处理上已覆盖并多数优于 RM，真正需要补的只有 3 个点。**

---

## 0. 一句话结论

本项目并不是"没有文件处理"，而是一套**比 RM 更完整、更严格**的管线：

- RM 的路线是「**统一成 EPUB 目录 → 自绘/JS 分页**」；
- 本项目的路线是「**一切格式（txt/epub/zip/mobi/azw3/pdf/rtf/docx/fb2/html/md…）先经原生转成 EPUB → 解析 EPUB → 存 `original(epub) + 章节正文 + 元数据`**」，正文按字符流式切分，阅读用 Flutter 自绘分页 + 字符坐标。

两者在"文件处理"的核心目标上一致（离线、鲁棒、流式、限流、防路径穿越），本项目的**格式覆盖、ZIP 完整性校验、编码识别、内存约束**均达到或超过 RM。因此**不要用 RM 的实现替换本项目**，只需"取长补短"。

---

## 1. 模块级对照矩阵

| 能力 | RM 2.3.5B3 实现（类/方法） | 本项目实现（文件/函数） | 结论 |
|---|---|---|---|
| 外部"打开"接管 | `MainActivity.l()`（ACTION_VIEW, epub/plain, content/file） | `book_documents.dart` + `BookOpenRequests.kt`（MIME→扩展名，含 epub/azw3/mobi/txt…） | **本项目更广**（覆盖更多 MIME） |
| 选择器 / SAF 目录扫描 | FileKit + `SetAutoScanDirectory` | `LocalBookScanner` / `BookFolderScanner.kt` / `BookFolderIndex.kt` | 持平，本项目更完整 |
| 归档导入 | RAR/RAR5、BZIP2（7-Zip-JBinding）；EPUB(zip) | 仅 **ZIP**（`BookArchiveImport.unpack`，`java.util.zip`）＋ 递归单层；支持 zip 内多本书、≤200 本 | **RM 多 RAR/7z/BZ2，本项目缺** |
| ZIP 安全 | 过滤 `__MACOSX`、单层包裹上提 | 路径穿越/绝对路径/反斜杠拒绝、CRC/本地头/Zip64 校验、坏条目恢复（`local_book_archive.dart`） | **本项目显著更强** |
| TXT 编码识别 | UTF-16 BOM → UTF-8 → 失败/出现 U+FFFD 回退 GBK | 原生 `BookTextDecoder`：UTF-16LE/BE BOM → UTF-8 严格(REPORT) → UniversalDetector（BIG5→Big5-HKSCS 否则 GB18030），**流式**转 UTF-8 | **本项目更强**（流式、Big5、严格解码） |
| TXT 章节切分 | `TxtProcessor` 正则 + 192KB 分片 | `local_text_import.dart`：可配置规则、4000 字符物理行切分（代理对安全）、10 万字符/章、1 万章上限 | 持平，本项目更可控 |
| 统一格式 | TXT→EPUB 目录 | 原生 `BookEpubWriter` + `BookMarkupImport` 把 **10+ 格式** 转成 EPUB | **本项目更广** |
| EPUB 解析 | container→opf→spine→nav/ncx；jsoup | `local_books.dart`：container→rootfile→manifest(media-type/fallback)→ncx/nav→spine；`local_epub_markup.dart` | 持平，本项目更严 |
| 单层包裹/`__MACOSX` | `b48.o`/`tm7.f` 扁平化 | 通过 OPF 相对路径天然消解；zip 解包时过滤（`BookArchiveImport:71`、`portable_book_prepare:333`） | 持平（本项目模型上不需要扁平化） |
| DRM 判定 | 无明确 DRM 策略 | `local_books.dart` 读 `META-INF/encryption.xml`，仅放行 IDPF/Adobe 字体混淆，其余拒绝 | **本项目更强** |
| 内嵌字体混淆/子集化 | 读 `.font-obfuscated` 标记 + `libreamicro_font_subset.so` 子集化 | `local_books.dart` **显式忽略**出版方字体（用统一阅读字体）；无子集化 | **RM 独有（可选）** |
| 内嵌大图降采样 | `b48.a()`：>200KB 图片降到 200KB | 非封面图保留原始字节在 EPUB，按需解码；封面用 `ResizeImage` | RM 有"导入期降采样"，本项目按需解码，**优先级低** |
| 存储模型 | 解包后的 **EPUB 目录树** + `bookmarks` | `<root>/<id>/`：`book.json` + `original`(epub) + `cNN.txt`（可 gzip）+ layout 目录 | 本项目 **text-first 更优**，不建议改 |
| 导出/备份 | 重新打包 `book.epub`+cover/banner/bookmarks，SHA-256 增量 | `book_sync.dart`/`library_backup.dart`/`BookEpubWriter.kt`，zip 打包 `books/$i/decoded.txt` 等 | 持平，各有格式 |
| 进度/定位 | EPUB **CFI** | 字符偏移 `reader_coordinate_map`/`reader_page_anchor` | 本项目已够用，不建议引入 CFI |
| 阅读分页 | QuickJS `org.epub.html` 虚拟页 + CFI | Flutter 自绘分页（`reader_pagination.dart` 等） | 架构不同，**不照搬** |

---

## 2. 真正值得"参考修改"的 3 个点（按性价比排序）

### ① （推荐）EPUB 内嵌字体：去混淆 + 子集化
RM 的做法：导入后保留 `META-INF/.font-obfuscated`，对 IDPF/Adobe 混淆的字体去混淆，再用原生库做子集化，从而**还原出版方排版**。
本项目现状：`local_books.dart:381-399` 已能识别 `encryption.xml` 里的
`http://www.idpf.org/2008/embedding`（IDPF）与 `http://ns.adobe.com/pdf/enc#RC`（Adobe），但**主动忽略**出版方字体、改用统一阅读字体。

落地改法（不改变默认行为，做成"书级可选"）：
1. 新增纯 Dart 工具 `lib/epub_font_obfuscation.dart`
   - IDPF：key = SHA-1(`unique-identifier` 去空白)，对前 1040 字节逐字节 XOR；
   - Adobe：key = 16 字节 UUID，对前 1024 字节 XOR；
   - 参考 `d29.java`/`ehp` 的逻辑等价实现。
2. 在 `local_books.dart` 解析到加密字体时：若 `algorithm` ∈ {IDPF, Adobe}，读字体字节 → 去混淆 → 记为该书可用字体（写入 layout 目录或 `fonts/`）。
3. 阅读端：当"使用出版方字体"开关打开且该书有内嵌字体时，注册为书级 fontFamily（`font_settings_page`/`reader_appearance` 已支持字体族切换）。
4. 子集化（可选、后期）：仅当导出/备份体积优化需要时，做 glyph 子集（Dart 可用 `fontTools` 不可行，需原生，优先级后置）。

风险：中（PNG 不受影响；仅字体）。收益：**对齐"1:1 还原多看排版"**。

### ② 归档格式：补 RAR/RAR5/7z/BZ2（成本高，看需求）
RM：`w8e.c()` 试 RAR5/RAR，`s0f` 处理 BZIP2。
本项目：`BookArchiveImport.extensions` 只有 `txt/epub/zip` + kindle + markup，**不含 rar/7z**。

落地改法：
- 在 `BookArchiveImport.kt` 增加 `"rar","rar5","7z","bz2","tar","gz"`；
- 引入解包库：`junrar`（RAR）、`org.apache.commons:commons-compress`（7z/tar/bz2/gz），或直接接 7-Zip-JBinding（与 RM 同源）；
- `unpack()` 按扩展名分派；沿用现有 1 GiB 展开上限、≤200 本、路径校验、CRC 校验。

风险：高（新增原生依赖、体积+编译配置）。收益：覆盖"整包下载的压缩书源"。
> 若没有 RAR/7z 书源需求，**建议先不做**。

### ③ 内嵌大图导入期降采样（收益小，可选）
RM：单图 >200KB 且为图片时降到 200KB（`b48.a`）。
本项目：非封面图保留原字节、按需解码，通常无内存问题；仅在"海量插图+低端机"cache 压力大时有意义。

落地改法：`local_books.dart` 的 `saveImage` 分支对非封面图做"宽高上限/字节上限"重编码（Flutter 侧用 `instantiateImageCodec(targetWidth)` 在 isolate 重编码为 WebP/JPEG），或阅读端统一 `ResizeImage`。**优先级最低。**

---

## 3. 明确"不建议照搬"的点

- **不要让本项目改成 RM 的"EPUB 目录树存储"**：本项目 text-first（`original`+`cNN.txt`+`book.json`）在正文渲染、增量升级（`local_book_maintenance._upgradeStoredEpub`）、gzip 压缩（`local_text_storage.compactLocalText`）上更成熟；改目录树只会增加 IO 与维护成本。
- **不要替换 TXT 编码/切分**：`BookTextDecoder` 已流式 + 严格 + Big5，优于 RM 的一次性 `new String(bytes)`。
- **不要引入 EPUB CFI**：本项目字符坐标（`reader_coordinate_map`）已满足定位/批注，CFI 会牵动大量渲染与存储代码。
- **不要替换 ZIP 处理**：本项目 `local_book_archive.dart` 的校验强度（CRC/本地头/Zip64/坏条目恢复）高于 RM。

---

## 4. 若要做，改哪里（精确落点清单）

| 目标 | 文件 | 动作 |
|---|---|---|
| 字体去混淆工具 | 新增 `lib/epub_font_obfuscation.dart` | IDPF/Adobe XOR，纯 Dart + 单测 |
| 接入解析 | `lib/local_books.dart`（encryption.xml 旁，~363-399） | 识别算法后调用去混淆，记录书级字体 |
| 书级字体开关 | `lib/font_settings_page.dart` / `lib/reader_appearance.dart` | 增加"使用出版方字体" |
| 归档扩展 | `android/.../BookArchiveImport.kt`（`extensions`/`limit`/`unpack`） | 加 rar/7z/bz2/tar + 分派 |
| 大图降采样 | `lib/local_books.dart` `saveImage` 分支 | 宽高/字节上限重编码 |

---

## 5. 建议的下一步

- 若目标是**排版还原**：做 ①（字体去混淆，纯 Dart、可单测、低风险）。
- 若目标是**书源兼容**：做 ②（RAR/7z，需原生依赖）。
- 若只是**性能优化**：做 ③（收益最小）。

> 本项目文件处理整体已达标，以上为"锦上添花"，非必须。
