import 'release_notices.dart';

class ReleaseSection {
  const ReleaseSection(this.title, this.items);
  final String title;
  final List<String> items;
}

const releaseFreeNotice = '**本项目完全免费，请勿购买所谓付费版、激活码或解锁服务。**';
const releaseProjectNotice =
    '墨读由「阅读」（Legado）与「轻小说文库」融合而来，作者：阜羊、九弦。它是第三方阅读客户端，不运营在线书库、不自行发布小说资源。在线内容来自你启用的书源，本地书籍由你自行导入，安装包不附带小说文件或书源。';
const releaseRightsNotice =
    '小说、封面和插图归各自权利人所有。请仅使用有权访问的内容，遵守来源网站规则，不得绕过访问限制、破解 DRM，或未经许可传播、出售内容。';
const releaseMaintenanceNotice =
    '后续版本通过当前仓库的 GitHub Release 发布，可在「关于墨读」中检查更新。';
const _shelfSelection = '书架、发现、本地与阅读器沿用原有 Flutter 界面与动效，保持一致的视觉与交互。';
const _discoveryShelf =
    '发现页恢复立体书架：榜单前三本以上方档案架呈现，可左右翻阅；下方「更多书籍」保留完整榜单，支持列表或宫格两种排布。';
const _bookOverrides = '书籍详情可直接修改书名、作者、简介、备注、自定义标签与正文地址，并可置顶与标记已读。';
const _readerConversion = '阅读设置支持简繁显示与标点挤压，正文、章名和目录同步生效。';
const _readerEffects = '正文可加阴影与下划线，标题字号支持跟随正文或固定磅值，夜间可对插图降亮度或反色。';
const _headerFooter = '页眉页脚六个槽位可自定义，替换净化按 Legado 正则语义执行。';
const _listening = '听书支持对白单独指定音色，阅读页出现迷你控制条，支持自动预下载与电子墨水模式。';
const _sources = '内置 27 个经过联网校验的 Legado 文字书源，可直接搜索、换源、看目录与正文；仍可在「我的 - 书源」里导入、从链接导入、从剪贴板导入或导出你自己的书源 JSON。';
const _autoPrune = '书源搜索会自动记录每个来源的连续失败次数，整轮搜索跑完后达到阈值的失效书源自动移除并提示；开关与阈值在「我的 - 书源 - 书源操作 - 失效书源自动清理」里，默认开启、连续失败 3 次。';
const _sourceImport = '书源与订阅源都支持从链接导入、从剪贴板读取，兼容阅读的 yuedu:// 分享链接；下载失败时会自动更换 UA 与超时重试。';
const _fasterSearch = '搜索按书源真实响应时间排期并并发发起，首屏结果明显更快；订阅源抓取补上了浏览器 UA 与重定向跟随。';
const _codeAudit = '全量代码审查修复：换源搜索不再误判书源失效、并发上限按书源数正确生效、正文脚本内容不再混入图片、GBK 编码的订阅源可以正常解析、阅读偏好与备份恢复遇到脏数据不再整份失效。';
const _engineHardening =
    '书源引擎加固：规则脚本死循环会在超时后自动中止，不再卡住整轮搜索；网页登录用的 WebView 在超时或渲染进程崩溃后会彻底释放；解密字体、远端 JS 规则与规则缓存都设了上限，长时间阅读不再持续吃内存。';
const _webBrowser =
    '新增应用内网页浏览器：订阅页右上角菜单可以「在应用内浏览订阅页面」「在系统浏览器打开订阅页面」，文章也默认在应用内打开；网页里的脚本、视频、登录与跳转都能正常走，只拦 intent:// 这类外部 scheme。';
const _singleUrl =
    '网页型订阅源（Legado 的 singleUrl）现在能真正打开了：这类源没有文章规则，只有一个整页，以前会被当成 RSS 解析而报「加载失败」，现在直接按单页呈现并可用内置浏览器阅读。';
const _errorDetail = '订阅源加载失败时会带上具体原因（HTTP 状态、解析报错或网络异常摘要），不再是笼统的「请检查网络后重试」。';
const _recall =
    '阅读时选中任意词句，工具条新增「前文回溯」：软件会从你读到的位置往前逐章检索这个词句，弹出窗口列出所有更早的出现位置并显示上下文，只看前文、绝不显示后文，避免剧透；点任意一条直接跳回原处。默认只查已缓存章节，可随时点「联网检索未缓存的章节」。整句在前面没有原样重复时，可一键改用句内片段重查。';
const _perfConcurrency =
    '低性能档（省电 / 电子墨水）下，书源搜索的并发上限从固定 24 降到 8，发热与掉帧明显缓解；'
    '默认档仍为 24，搜索行为与上一版完全一致。';
const _testHarness =
    '新增单元测试基建：章节标题解析与预下载章序两个纯函数模块共 30 个用例，'
    '覆盖空输入、越界、重复标题等边界；产品代码零改动。';
const _docsAndChangelog =
    '补齐工程文档：内置书源「逻辑源 + 镜像列表」数据草案（27 条入口归并为 18 个逻辑源）、'
    '离线缓存配额与回溯索引两份设计方案（均未实装）、两个巨型文件的拆分盘点，'
    '以及 CHANGELOG 缺失的 1.0.x 说明。';
const _cacheQuota =
    '离线缓存新增总量上限与自动淘汰：默认 512 MB，低性能档 256 MB，超过就按「最久未写」'
    '整本清理。书架收藏与有阅读记录的书永不自动清理；受保护内容本身超限时改为停写新缓存，'
    '不会删掉你正在读的书。';
const _recallIndex =
    '前文回溯新增章节候选索引：缓存正文时顺手记下每章的词句指纹，查询时直接跳过'
    '必然不含该词句的章节，读得越深省得越多。索引只缩小范围，命中仍由原文判定，'
    '所以结果与以前完全一致；老缓存章节照旧全扫，不会漏。';
const _artCleanup =
    '清理了 16 个已无任何界面、脚本与小组件引用的历史插画素材（约 22 MB）。这些素材'
    '本来就不进安装包，删掉不影响 App 体积与显示，只是让每次 clone / fork 少背 22 MB；'
    '当前在用的那一套插画完全不动。';
const _release111Changes = [
  _cacheQuota,
  _recallIndex,
  _artCleanup,
];

const _maintenanceChanges = [
  _perfConcurrency,
  _testHarness,
  _docsAndChangelog,
];

const _changes = [
  _recall,
  _discoveryShelf,
  _webBrowser,
  _singleUrl,
  _errorDetail,
  _engineHardening,
  _codeAudit,
  _autoPrune,
  _sourceImport,
  _fasterSearch,
  _sources,
  _shelfSelection,
  _bookOverrides,
  _readerConversion,
  _readerEffects,
  _headerFooter,
  _listening,
];
const _androidInstall =
    '**Android**：本构建包含 arm64-v8a、armeabi-v7a 与 x86_64 三种 ABI，包名为 legado.wenku。';
const _iosInstall = '**iOS**：本次发布未提供 IPA。';
const _harmonyInstall = '**HarmonyOS**：本次发布未提供 HAP。';
const _backup = '升级、整理存储或同步前，请先备份重要书籍和阅读记录。';
const publicReleaseNotes =
    '''
### 免费使用

$releaseFreeNotice

$releaseProjectNotice

$releaseRightsNotice

### 支持范围

**$currentReleaseSourcePolicy**

### 本次更新（1.1.1）

- $_cacheQuota
- $_recallIndex
- $_artCleanup

### 上一版（1.1.0）

- $_perfConcurrency
- $_testHarness
- $_docsAndChangelog

### 功能一览（沿用 1.0.8）

- $_shelfSelection
- $_bookOverrides
- $_readerConversion
- $_readerEffects
- $_headerFooter
- $_listening

### 后续维护

$releaseMaintenanceNotice

### 安装说明

- $_androidInstall
- $_iosInstall
- $_harmonyInstall

$_backup
''';
const currentReleaseNotes = publicReleaseNotes;
const currentReleaseSummary = [
  releaseFreeNotice,
  currentReleaseSourcePolicy,
  ..._release111Changes,
  ..._maintenanceChanges,
  ..._changes,
  releaseMaintenanceNotice,
];
const currentReleaseSections = [
  ReleaseSection('1.1.1 本次更新', [
    ..._release111Changes,
    releaseMaintenanceNotice,
    _androidInstall,
    _iosInstall,
    _harmonyInstall,
    _backup,
  ]),
  ReleaseSection('1.1.0 维护更新', [..._maintenanceChanges]),
  ReleaseSection('1.0.8 功能（本版沿用）', [..._changes]),
];
