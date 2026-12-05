import 'dart:convert';
import 'package:flutter/material.dart';
import 'archive_design.dart';
import 'chinese_conversion.dart';
import 'personal_images.dart' show validBackgroundId;
import 'reader_theme_presets.dart';
import 'reader_tip.dart';
import 'user_fonts.dart' show validFontChoice;

const minimumReaderFontSize = 10.0;
const maximumReaderFontSize = 27.0;
const defaultReaderFontSize = 17.0;
const defaultReaderLineHeight = 1.72;

/// 按名字取枚举值，名字不认识时回落默认值。
///
/// `Enum.values.byName` 在名字不存在时抛 `ArgumentError`，而阅读偏好是从持久化
/// JSON 还原的：用户降级安装、手工改过备份、或旧版本写过将来才有的枚举值，
/// 都会让整份阅读偏好被 [ReaderPreferences.fromRecord] 的兜底重建（等于全丢）。
T _readerEnum<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is! String) return fallback;
  for (final item in values) {
    if (item.name == name) return item;
  }
  return fallback;
}

enum ReaderPaper {
  system('跟随外观'),
  milk('奶白', background: Color(0xFFF6F5EF)),
  parchment('羊皮纸', background: Color(0xFFEDE2CA)),
  sage('浅苔', background: Color(0xFFE4EBDD)),
  night('夜读', background: ArchiveDesign.darkBackground),

  /// Legado 内置阅读样式（`readConfig.json`）的配色。只应用底色与文字色，
  /// 不覆盖字号、字体、边距等排版；夜间值在应用深色外观时使用。
  legadoWechat(
    '微信读书',
    background: Color(0xFFC0EDC6),
    ink: Color(0xFF0B0B0B),
    nightBackground: Color(0xFF000000),
    nightInk: Color(0xFFADADAD),
  );

  const ReaderPaper(
    this.label, {
    this.background,
    this.ink,
    this.nightBackground,
    this.nightInk,
  });
  final String label;
  final Color? background, ink, nightBackground, nightInk;
}

enum ReaderThemeMode {
  follow('跟随应用'),
  day('日间'),
  night('夜间');

  const ReaderThemeMode(this.label);
  final String label;
}

class ReaderLook {
  const ReaderLook({
    this.paper = ReaderPaper.system,
    this.theme,
    this.backgroundImage,
    this.baseColor,
    this.textColor,
    this.accent,
    this.highlight,
    this.chromeColor,
  });

  final ReaderPaper paper;
  final ReaderThemeSelection? theme;
  final String? backgroundImage;
  final Color? baseColor, textColor, accent, highlight, chromeColor;
  String get choiceKey =>
      theme == null ? 'paper:${paper.name}' : 'theme:${theme!.id}';
  String get label => theme?.name ?? paper.label;
  bool sameChoice(ReaderLook other) =>
      theme?.id == other.theme?.id &&
      (theme != null || paper == other.paper) &&
      backgroundImage == other.backgroundImage &&
      theme?.imageUrl == other.theme?.imageUrl;

  Map<String, Object?> toJson() => {
    'paper': paper.name,
    if (baseColor != null) 'baseColor': baseColor!.toARGB32(),
    if (textColor != null) 'textColor': textColor!.toARGB32(),
    if (accent != null) 'accent': accent!.toARGB32(),
    if (highlight != null) 'highlight': highlight!.toARGB32(),
    if (chromeColor != null) 'chromeColor': chromeColor!.toARGB32(),
    if (theme != null) 'theme': theme!.toJson(),
    if (backgroundImage != null) 'backgroundImage': backgroundImage,
  };

  factory ReaderLook.fromJson(Map<String, dynamic> json) {
    final image = json['backgroundImage'];
    if (image != null && !validBackgroundId(image)) {
      throw const FormatException('阅读背景记录有误');
    }
    final rawTheme = json['theme'];
    return ReaderLook(
      paper:
          ReaderPaper.values
              .where((paper) => paper.name == json['paper'])
              .firstOrNull ??
          ReaderPaper.system,
      theme: rawTheme == null
          ? null
          : ReaderThemeSelection.fromJson(rawTheme as Map<String, dynamic>),
      backgroundImage: image as String?,
      baseColor: json['baseColor'] is int ? Color(json['baseColor']) : null,
      textColor: json['textColor'] is int ? Color(json['textColor']) : null,
      accent: json['accent'] is int ? Color(json['accent']) : null,
      highlight: json['highlight'] is int ? Color(json['highlight']) : null,
      chromeColor: json['chromeColor'] is int
          ? Color(json['chromeColor'])
          : null,
    );
  }
}

enum ReaderMode {
  scroll('上下滚动'),
  paged('横排翻页'),
  vertical('竖排翻页');

  const ReaderMode(this.label);
  final String label;
  bool get paginated => this != scroll;
}

enum ReaderVerticalLatinOrientation {
  rotated('随文旋转'),
  upright('逐字直立');

  const ReaderVerticalLatinOrientation(this.label);
  final String label;
}

/// Stored layout keys may also carry typography and content-filter suffixes.
/// Read the mode token rather than requiring it to be the last field.
bool readerLayoutIsPaginated(String layout) => layout
    .split('|')
    .any(
      (section) =>
          !section.startsWith('languages=') &&
          section
              .split(':')
              .any((part) => part == 'paged' || part == 'vertical'),
    );

enum ReaderTapLayout {
  standard('常规'),
  rightHand('右手'),
  leftHand('左手'),
  custom('九宫格');

  const ReaderTapLayout(this.label);
  final String label;
}

enum ReaderTapAction {
  controls('显示／隐藏控件'),
  previous('上一页'),
  next('下一页'),
  previousChapter('上一章'),
  nextChapter('下一章'),
  catalogue('目录'),
  bookmark('加书签'),
  find('正文查找'),
  playback('暂停／继续听书'),
  none('无动作');

  const ReaderTapAction(this.label);
  final String label;

  static const defaultGrid = [
    previous,
    controls,
    next,
    previous,
    controls,
    next,
    previous,
    controls,
    next,
  ];

  static List<ReaderTapAction> readGrid(Object? raw) {
    if (raw is! List || raw.length != 9) return defaultGrid;
    final actions = [
      for (final value in raw)
        values.where((action) => action.name == value).firstOrNull,
    ];
    if (actions.contains(null) || !actions.contains(controls)) {
      return defaultGrid;
    }
    return List.unmodifiable(actions.cast<ReaderTapAction>());
  }

  static int cell(double x, double y) =>
      (y * 3).floor().clamp(0, 2) * 3 + (x * 3).floor().clamp(0, 2);
}

List<int> _pageKeys(Object? raw) => raw is List
    ? List.unmodifiable(
        raw.whereType<int>().where((code) => code > 0 && code <= 65535).toSet(),
      )
    : const [];

enum ReaderPageEffect {
  staggered('段落接续'),
  none('无动画'),
  slide('平移'),
  cover('覆盖'),
  paper('纸页翻动'),
  fade('渐隐'),
  parallax('视差（实验）');

  const ReaderPageEffect(this.label);
  final String label;

  Duration get duration => switch (this) {
    staggered => const Duration(milliseconds: 620),
    none => Duration.zero,
    slide => const Duration(milliseconds: 300),
    cover => const Duration(milliseconds: 340),
    paper => const Duration(milliseconds: 440),
    fade => const Duration(milliseconds: 300),
    parallax => const Duration(milliseconds: 340),
  };
}

enum ReaderPageSpeed {
  // 越靠前越慢。已有 relaxed/normal/quick 的名称与倍率保持不变，保证旧记录可解析。
  slowest('极缓', 2),
  relaxed('舒缓', 1.35),
  normal('标准', 1),
  quick('利落', .7),
  fastest('极速', .5);

  const ReaderPageSpeed(this.label, this.durationScale);
  final String label;
  final double durationScale;

  Duration durationFor(ReaderPageEffect effect) => Duration(
    microseconds: (effect.duration.inMicroseconds * durationScale).round(),
  );
}

enum ReaderTextWeight {
  light('细体', FontWeight.w300),
  regular('常规', FontWeight.w400),
  medium('适中', FontWeight.w500),
  bold('加粗', FontWeight.w600);

  const ReaderTextWeight(this.label, this.weight);
  final String label;
  final FontWeight weight;
}

/// 正文下划线样式，对齐 Legado 的 `underline` / `dottedLine`。
enum ReaderTextUnderline {
  none('不显示'),
  solid('实线'),
  dotted('点线'),
  dashed('虚线');

  const ReaderTextUnderline(this.label);
  final String label;

  TextDecoration? get decoration =>
      this == none ? null : TextDecoration.underline;

  TextDecorationStyle get decorationStyle => switch (this) {
    none || solid => TextDecorationStyle.solid,
    dotted => TextDecorationStyle.dotted,
    dashed => TextDecorationStyle.dashed,
  };

  static ReaderTextUnderline fromName(Object? value) =>
      values.firstWhere((item) => item.name == value, orElse: () => none);
}

enum ReaderTitlePosition {
  start('左对齐'),
  center('居中'),
  hidden('隐藏标题');

  const ReaderTitlePosition(this.label);
  final String label;
}

/// 正文内图片的点按行为。默认沿用「点按查看大图」；选「禁用点按」后正文图片
/// 不再拦截点按，让点按落到翻页 / 控件切换的可点区域上。
enum ReaderImageTap {
  open('查看大图'),
  switchChrome('显示/隐藏控件'),
  none('禁用点按');

  const ReaderImageTap(this.label);
  final String label;
}

/// 夜间正文插图的处理方式，对齐 Legado 的 `imageNightMode`。
enum ReaderImageNightMode {
  none('不处理'),
  dim('降低亮度'),
  invert('反色');

  const ReaderImageNightMode(this.label);
  final String label;

  static ReaderImageNightMode fromName(Object? value) =>
      values.firstWhere((item) => item.name == value, orElse: () => none);
}

/// Reader-only settings: changing paper never changes the rest of the app.
class ReaderPreferences {
  const ReaderPreferences({
    this.paper = ReaderPaper.system,
    this.theme,
    this.nightLook,
    this.themeMode = ReaderThemeMode.follow,
    this.recentLooks = const [],
    this.dayShelf = const [],
    this.nightShelf = const [],
    this.margin = 16,
    this.marginLeft,
    this.marginRight,
    this.marginTop = 0,
    this.marginBottom = 0,
    this.paragraphGap = 12,
    this.paragraphGapOverride = false,
    this.catalogueReversed = false,
    this.indentCount = 2,
    this.justify = true,
    this.avoidWidowsOrphans = false,
    this.chineseConversion = ReaderChineseConversion.follow,
    this.compressPunctuation = false,
    this.fallbackFont = 'system',
    this.italic = false,
    this.tapPaging = true,
    this.tapBothSidesNext = false,
    this.volumePaging = false,
    this.brightness,
    this.autoScrollSpeed = 24,
    this.mode = ReaderMode.paged,
    this.verticalLatinOrientation = ReaderVerticalLatinOrientation.rotated,
    this.tapLayout = ReaderTapLayout.standard,
    this.tapGrid = ReaderTapAction.defaultGrid,
    this.previousKeys = const [],
    this.nextKeys = const [],
    this.edgeBrightness = false,
    this.pageEffect = ReaderPageEffect.staggered,
    this.pageSpeed = ReaderPageSpeed.normal,
    this.hideSystemStatus = false,
    this.showStatusInfo = true,
    this.chapterEntrance = false,
    this.preDownloadAhead = 1,
    this.preDownloadBehind = 0,
    this.nightTextBrightness = .82,
    this.letterSpacing = .1,
    this.textWeight = ReaderTextWeight.regular,
    this.textShadow = false,
    this.shadowRadius = 3,
    this.shadowDx = 0,
    this.shadowDy = 1,
    this.shadowOpacity = .35,
    this.underline = ReaderTextUnderline.none,
    this.underlineThickness = 1,
    this.titleScale = 1.2,
    this.titleSizeRelative = true,
    this.titleSize = 22,
    this.titleDivider = false,
    this.titleWeight = ReaderTextWeight.bold,
    this.titlePosition = ReaderTitlePosition.center,
    this.titleTopSpacing = 95,
    this.titleBottomSpacing = 28,
    this.pagedChapterHeading = true,
    this.imageTap = ReaderImageTap.open,
    this.imageNightMode = ReaderImageNightMode.none,
    this.imageMaxHeightRatio = 1,
    this.imageNightDim = .35,
    this.statusSideInset = 0,
    this.statusFontSize = 12,
    this.statusTopOffset = 0,
    this.backgroundImage,
    this.backgroundOpacity = .18,
    this.backgroundFit = BoxFit.cover,
    this.headerTips = const [ReaderTip.none, ReaderTip.none, ReaderTip.none],
    this.footerTips = const [ReaderTip.none, ReaderTip.none, ReaderTip.none],
    this.tipWeight = ReaderTextWeight.regular,
    this.tipItalic = false,
    this.tipDivider = false,
    this.headerPadding = const EdgeInsets.symmetric(
      horizontal: 24,
      vertical: 8,
    ),
    this.footerPadding = const EdgeInsets.symmetric(
      horizontal: 24,
      vertical: 8,
    ),
    this.dockActions = defaultDockActions,
  });

  factory ReaderPreferences.initial() =>
      ReaderPreferences(theme: readerPaperThemes.first.selection);

  ReaderPreferences resetTypography() {
    const defaults = ReaderPreferences();
    return copyWith(
      margin: defaults.margin,
      marginTop: defaults.marginTop,
      marginBottom: defaults.marginBottom,
      paragraphGap: defaults.paragraphGap,
      paragraphGapOverride: defaults.paragraphGapOverride,
      indentCount: defaults.indentCount,
      justify: defaults.justify,
      avoidWidowsOrphans: defaults.avoidWidowsOrphans,
      letterSpacing: defaults.letterSpacing,
      textWeight: defaults.textWeight,
      italic: defaults.italic,
      titleScale: defaults.titleScale,
      titleWeight: defaults.titleWeight,
      titlePosition: defaults.titlePosition,
      titleTopSpacing: defaults.titleTopSpacing,
      titleBottomSpacing: defaults.titleBottomSpacing,
      pagedChapterHeading: defaults.pagedChapterHeading,
      headerPadding: defaults.headerPadding,
      footerPadding: defaults.footerPadding,
    );
  }

  final ReaderPaper paper;

  /// Legado 远程主题；存在时覆盖 [paper] 的底色和文字色。
  final ReaderThemeSelection? theme;
  final ReaderLook? nightLook;
  final ReaderThemeMode themeMode;
  final List<ReaderLook> recentLooks;
  final List<ReaderLook> dayShelf, nightShelf;

  List<ReaderLook> shelf(bool night) {
    final active = lookFor(night);
    final saved = night ? nightShelf : dayShelf;
    return <String, ReaderLook>{
      if (saved.isEmpty)
        for (final paper
            in (night
                ? [
                    ReaderPaper.system,
                    ReaderPaper.night,
                    ReaderPaper.legadoWechat,
                  ]
                : [
                    ReaderPaper.system,
                    ReaderPaper.milk,
                    ReaderPaper.parchment,
                    ReaderPaper.sage,
                    ReaderPaper.legadoWechat,
                  ]))
          'paper:${paper.name}': ReaderLook(paper: paper),
      for (final look in night ? nightShelf : dayShelf) look.choiceKey: look,
      active.choiceKey: active,
    }.values.toList();
  }

  ReaderPreferences saveCard(bool night, ReaderLook look) {
    final cards = <String, ReaderLook>{
      for (final card in shelf(night)) card.choiceKey: card,
      look.choiceKey: look,
    }.values.toList();
    final updated = night
        ? copyWith(nightShelf: cards)
        : copyWith(dayShelf: cards);
    return lookFor(night).choiceKey == look.choiceKey
        ? updated.setLook(night, look, remember: false)
        : updated;
  }

  ReaderPreferences removeCard(bool night, ReaderLook look) {
    final cards = shelf(night);
    if (cards.length <= 1 ||
        !cards.any((card) => card.choiceKey == look.choiceKey)) {
      return this;
    }
    final remaining = cards
        .where((card) => card.choiceKey != look.choiceKey)
        .toList();
    final next = lookFor(night).choiceKey == look.choiceKey
        ? setLook(night, remaining.first, remember: false)
        : this;
    return night
        ? next.copyWith(nightShelf: remaining)
        : next.copyWith(dayShelf: remaining);
  }

  Iterable<ReaderLook> recentFor(bool night) =>
      recentLooks.where((look) => !look.sameChoice(lookFor(night))).take(4);

  bool usesNight(bool appDark) => switch (themeMode) {
    ReaderThemeMode.follow => appDark,
    ReaderThemeMode.day => false,
    ReaderThemeMode.night => true,
  };

  ReaderLook lookFor(bool night) {
    final active = night && nightLook != null
        ? nightLook!
        : ReaderLook(
            paper: paper,
            theme: theme,
            backgroundImage: backgroundImage,
          );
    final saved = (night ? nightShelf : dayShelf)
        .where((card) => card.choiceKey == active.choiceKey)
        .firstOrNull;
    return saved == null
        ? active
        : ReaderLook(
            paper: active.paper,
            theme: active.theme,
            backgroundImage: active.backgroundImage,
            baseColor: saved.baseColor,
            textColor: saved.textColor,
            accent: saved.accent,
            highlight: saved.highlight,
            chromeColor: saved.chromeColor,
          );
  }

  ReaderPreferences setLook(
    bool night,
    ReaderLook look, {
    bool remember = true,
  }) {
    final previous = lookFor(night);
    final history = remember && !look.sameChoice(previous)
        ? <ReaderLook>[
            look,
            previous,
            ...recentLooks.where(
              (item) => !item.sameChoice(previous) && !item.sameChoice(look),
            ),
          ].take(5).toList(growable: false)
        : recentLooks;
    if (night) return copyWith(nightLook: look, recentLooks: history);
    return copyWith(
      paper: look.paper,
      theme: look.theme,
      backgroundImage: look.backgroundImage,
      clearBackground: look.backgroundImage == null,
      nightLook: lookFor(true),
      recentLooks: history,
    );
  }

  ReaderPreferences removeBackground(String image) {
    final used =
        backgroundImage == image ||
        nightLook?.backgroundImage == image ||
        recentLooks.any((look) => look.backgroundImage == image);
    if (!used) return this;
    final night = nightLook;
    return copyWith(
      clearBackground: backgroundImage == image,
      nightLook: night != null && night.backgroundImage == image
          ? ReaderLook(paper: night.paper, theme: night.theme)
          : night,
      recentLooks: recentLooks
          .where((look) => look.backgroundImage != image)
          .toList(),
    );
  }

  final double margin, paragraphGap, autoScrollSpeed;
  final bool paragraphGapOverride, catalogueReversed;
  // Null horizontal edges preserve old records and existing margin callers.
  final double? marginLeft, marginRight;
  final double marginTop, marginBottom;
  double get leftMargin => marginLeft ?? margin;
  double get rightMargin => marginRight ?? margin;
  double get bindingMargin => (leftMargin + rightMargin) / 2;

  /// 首行缩进字符数；0 表示不缩进。旧记录中的 `indent` 布尔值按 2 字迁移。
  final int indentCount;
  bool get indent => indentCount > 0;
  final bool justify, italic, tapPaging, tapBothSidesNext, volumePaging;
  final bool avoidWidowsOrphans;

  /// 正文与目录的简繁显示方式；只改渲染结果，缓存正文和阅读坐标仍是原文。
  final ReaderChineseConversion chineseConversion;

  /// 连续重复的全角标点压成一个；显示层替换，长度不变。
  final bool compressPunctuation;
  final String fallbackFont;
  final double? brightness;
  final ReaderMode mode;
  final ReaderVerticalLatinOrientation verticalLatinOrientation;
  final ReaderTapLayout tapLayout;
  final List<ReaderTapAction> tapGrid;
  final List<int> previousKeys, nextKeys;
  final bool edgeBrightness;
  final ReaderPageEffect pageEffect;
  final ReaderPageSpeed pageSpeed;
  final bool hideSystemStatus;
  final bool showStatusInfo;
  bool get showReaderStatus => hideSystemStatus && showStatusInfo;
  final bool chapterEntrance;

  /// 预下载：切章后顺带缓存后 N 章 / 前 M 章正文，离线和换章都更快。
  /// 只抓正文写进离线缓存，不预先分页，避免占内存。
  final int preDownloadAhead, preDownloadBehind;
  final double nightTextBrightness;
  final double letterSpacing;
  final ReaderTextWeight textWeight;

  /// 正文文字效果：阴影、下划线。对齐 Legado 的 `textShadow` / `underline` 等项，
  /// 只作用于正文样式，不改变分页测量之外的其他排版。
  final bool textShadow;
  final double shadowRadius, shadowDx, shadowDy, shadowOpacity;
  final ReaderTextUnderline underline;
  final double underlineThickness;

  /// 标题字号相对正文的倍数、字重、位置和上下留白。
  final double titleScale, titleTopSpacing, titleBottomSpacing;

  /// 标题字号可跟随正文字号缩放，也可用固定磅值；[titleDivider] 在标题下加细线。
  final bool titleSizeRelative, titleDivider;
  final double titleSize;
  final ReaderTextWeight titleWeight;
  final ReaderTitlePosition titlePosition;

  /// 翻页模式是否在正文顶部绘制「章号 + 章名」两行标题（对标 RM 阅读页）。
  final bool pagedChapterHeading;
  final ReaderImageTap imageTap;

  /// 夜间插图处理方式与降低亮度的程度（0–1）。
  final ReaderImageNightMode imageNightMode;
  final double imageNightDim;

  /// 插图最多占页面的比例（0.3–1），留白更多时图不会被撑满整屏。
  final double imageMaxHeightRatio;
  final double statusSideInset;
  final double statusFontSize, statusTopOffset;
  final String? backgroundImage;
  final double backgroundOpacity;
  final BoxFit backgroundFit;

  /// 页眉三槽（左 / 中 / 右）显示的信息位，默认全不显示，沿用现有布局。
  final List<ReaderTip> headerTips;

  /// 页脚三槽（左 / 中 / 右）显示的信息位，默认全不显示，沿用现有布局。
  final List<ReaderTip> footerTips;

  /// 页眉页脚信息条的字重、斜体与分隔线；字号沿用 `statusFontSize`。
  final ReaderTextWeight tipWeight;
  final bool tipItalic, tipDivider;

  /// 把信息位的字重与斜体作用在信息条样式上。
  TextStyle styleTip(TextStyle base) => base.copyWith(
    fontWeight: tipWeight.weight,
    fontStyle: tipItalic ? FontStyle.italic : FontStyle.normal,
  );

  /// 页眉 / 页脚信息条各自的上下左右内边距。
  final EdgeInsets headerPadding;
  final EdgeInsets footerPadding;

  /// 底部阅读栏显示的动作 id 列表（可自定义、可增删，见阅读器「更多」）。
  final List<String> dockActions;

  /// 底部栏最多能放几个动作；超过这个数量在窄屏上会挤到不可点。
  static const maxDockActions = 6;

  /// 底部栏默认动作：目录 / 书签 / 听书 / 查找 / 深浅色 / 设置。
  ///
  /// 换源、刷新是排障操作，默认放进右上角「更多」；用户可以在那里把它们
  /// 固定到底部栏。
  static const List<String> defaultDockActions = [
    'catalogue',
    'bookmarks',
    'listening',
    'find',
    'night',
    'settings',
  ];

  /// 固定的页眉槽位：左侧章节名 / 右侧时间（用户不再配置）。
  static const List<ReaderTip> fixedHeaderTips = [
    ReaderTip(value: ReaderTipValue.chapterTitle),
    ReaderTip.none,
    ReaderTip(value: ReaderTipValue.time),
  ];

  /// 固定的页脚槽位：左章节进度 / 中书名 / 右电量（信息位固定，不允许修改）。
  static const List<ReaderTip> fixedFooterTips = [
    ReaderTip(value: ReaderTipValue.page),
    ReaderTip(value: ReaderTipValue.bookName),
    ReaderTip(value: ReaderTipValue.battery),
  ];

  /// 页眉是否有任意自定义信息位；没有时这一区沿用阅读器原有布局。
  bool get hasCustomHeaderTips =>
      headerTips.any((t) => t.value != ReaderTipValue.none);

  /// 页脚是否有任意自定义信息位；没有时这一区沿用阅读器原有布局。
  bool get hasCustomFooterTips =>
      footerTips.any((t) => t.value != ReaderTipValue.none);

  /// 是否配置了任意自定义页眉 / 页脚；未配置时渲染层保持原有状态行。
  bool get hasCustomHeaderFooter => hasCustomHeaderTips || hasCustomFooterTips;

  bool get showTitle => titlePosition != ReaderTitlePosition.hidden;
  TextAlign get titleTextAlign => titlePosition == ReaderTitlePosition.center
      ? TextAlign.center
      : TextAlign.start;
  TextStyle titleStyle(TextStyle base) => base.copyWith(
    fontSize: titleSizeRelative
        ? (base.fontSize ?? 19) * titleScale
        : titleSize,
    height: 1.35,
    fontWeight: titleWeight.weight,
    color: base.color?.withValues(alpha: .9),
  );

  String get layoutKey {
    final geometry =
        leftMargin == 26 &&
            rightMargin == 26 &&
            marginTop == 8 &&
            marginBottom == 8 &&
            paragraphGap == 12 &&
            indentCount == 0 &&
            !justify &&
            mode == ReaderMode.scroll
        ? ''
        : '${leftMargin == rightMargin && marginTop == 8 && marginBottom == 8 ? '$leftMargin' : '$leftMargin,$marginTop,$rightMargin,$marginBottom'}:$paragraphGap:$indentCount:$justify';
    final modeKey = mode == ReaderMode.scroll ? '' : ':${mode.name}';
    final gapKey = paragraphGapOverride ? ':gap=custom' : '';
    final typographyKey =
        '${mode == ReaderMode.paged && avoidWidowsOrphans ? ':widows=1' : ''}'
        '${fallbackFont == 'system' ? '' : ':fallback=$fallbackFont'}'
        '${chineseConversion.explicit ? ':zh=${chineseConversion.name}' : ''}'
        '${compressPunctuation ? ':punct=1' : ''}';
    final textKey =
        letterSpacing == .1 &&
            textWeight == ReaderTextWeight.regular &&
            !italic &&
            !textShadow &&
            underline == ReaderTextUnderline.none
        ? ''
        : ':text=$letterSpacing,${textWeight.name}${italic ? ',italic' : ''}'
              '${textShadow ? ',shadow=$shadowRadius,$shadowDx,$shadowDy,$shadowOpacity' : ''}'
              '${underline == ReaderTextUnderline.none ? '' : ',ul=${underline.name},$underlineThickness'}';
    final titleKey =
        titleScale == 1.2 &&
            titleSizeRelative &&
            !titleDivider &&
            titleWeight == ReaderTextWeight.bold &&
            titlePosition == ReaderTitlePosition.start &&
            titleTopSpacing == 0 &&
            titleBottomSpacing == 28
        ? ''
        : ':title=$titleScale,${titleWeight.name},${titlePosition.name},$titleTopSpacing,$titleBottomSpacing'
              '${titleSizeRelative ? '' : ',$titleSize'}${titleDivider ? ',line' : ''}';
    if (mode == ReaderMode.vertical &&
        verticalLatinOrientation == ReaderVerticalLatinOrientation.upright) {
      return '$geometry$gapKey$textKey$titleKey:latin=upright$modeKey$typographyKey';
    }
    // 新排版规则使用独立后缀，基础布局键继续兼容旧记录。
    return '$geometry$gapKey$modeKey$textKey$titleKey$typographyKey';
  }

  Color background(bool appDark) {
    final dark = usesNight(appDark);
    final look = lookFor(dark);
    final paper = look.paper;
    if (look.baseColor != null) return look.baseColor!;
    if (look.theme case final selected?) {
      return dark ? selected.nightBackground : selected.background;
    }
    if (paper == ReaderPaper.system) {
      return dark ? ArchiveDesign.darkBackground : const Color(0xFFF7F7F2);
    }
    final backgroundColor = paper.background ?? const Color(0xFFF7F7F2);
    return dark ? paper.nightBackground ?? backgroundColor : backgroundColor;
  }

  Color controlForeground(bool appDark) {
    final dark = usesNight(appDark);
    final look = lookFor(dark);
    final paper = look.paper;
    if (look.textColor != null) return look.textColor!;
    if (look.theme case final selected?) {
      return dark ? selected.nightInk : selected.ink;
    }
    final themedInk = dark ? paper.nightInk ?? paper.ink : paper.ink;
    if (themedInk != null) return themedInk;
    return darkPaper(appDark) ? ArchiveDesign.darkInk : const Color(0xFF30352F);
  }

  bool darkPaper(bool dark) =>
      ThemeData.estimateBrightnessForColor(background(dark)) == Brightness.dark;

  Color foreground(bool dark) {
    final look = lookFor(usesNight(dark));
    if (look.textColor != null) return look.textColor!;
    return look.theme == null && look.paper.ink == null && darkPaper(dark)
        ? Color.lerp(
            background(dark),
            controlForeground(dark),
            nightTextBrightness,
          )!
        : controlForeground(dark);
  }

  /// 夜间插图滤镜；白天或选择「不处理」时返回 null。
  ///
  /// 只作用于正文插图，不影响封面和插图查看页——那些页面用户是主动打开的。
  ColorFilter? imageNightFilter(bool dark) {
    if (!dark || imageNightMode == ReaderImageNightMode.none) return null;
    return switch (imageNightMode) {
      ReaderImageNightMode.none => null,
      // 反色：RGB 取反，Alpha 透传。
      ReaderImageNightMode.invert => const ColorFilter.matrix([
        -1,
        0,
        0,
        0,
        255,
        0,
        -1,
        0,
        0,
        255,
        0,
        0,
        -1,
        0,
        255,
        0,
        0,
        0,
        1,
        0,
      ]),
      // 降亮度：按 imageNightDim 保留的比例压暗。
      ReaderImageNightMode.dim => () {
        final keep = (1 - imageNightDim).clamp(0.0, 1.0);
        return ColorFilter.matrix([
          keep,
          0,
          0,
          0,
          0,
          0,
          keep,
          0,
          0,
          0,
          0,
          0,
          keep,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]);
      }(),
    };
  }

  /// 把正文文字效果作用在已解析的正文样式上。
  ///
  /// 分页测量与最终绘制都用这一份结果，阴影和下划线不会让两者产生差异
  /// （二者都不参与行高计算）。
  TextStyle applyTextEffects(TextStyle style) {
    if (!textShadow && underline == ReaderTextUnderline.none) return style;
    final ink = style.color;
    return style.copyWith(
      shadows: textShadow && ink != null
          ? [
              Shadow(
                color: ink.withValues(alpha: shadowOpacity),
                blurRadius: shadowRadius,
                offset: Offset(shadowDx, shadowDy),
              ),
            ]
          : null,
      decoration: underline.decoration,
      decorationStyle: underline.decorationStyle,
      decorationColor: ink,
      decorationThickness: underline == ReaderTextUnderline.none
          ? null
          : underlineThickness,
    );
  }

  /// 页眉页脚使用独立的弱化色；未设置时沿用正文色，保持旧主题观感。
  Color chromeForeground(bool appDark) {
    final night = usesNight(appDark);
    final look = lookFor(night);
    return look.chromeColor ??
        look.theme?.chromeFor(night) ??
        controlForeground(appDark);
  }

  Map<String, Object?> toJson() => {
    if (nightLook != null) 'nightLook': nightLook!.toJson(),
    if (dayShelf.isNotEmpty)
      'dayShelf': dayShelf.map((card) => card.toJson()).toList(),
    if (nightShelf.isNotEmpty)
      'nightShelf': nightShelf.map((card) => card.toJson()).toList(),
    if (themeMode != ReaderThemeMode.follow) 'themeMode': themeMode.name,
    if (recentLooks.isNotEmpty)
      'recentLooks': [for (final look in recentLooks) look.toJson()],
    'paper': paper.name,
    if (theme != null) 'theme': theme!.toJson(),
    'margin': margin,
    if (marginLeft != null) 'marginLeft': marginLeft,
    if (marginRight != null) 'marginRight': marginRight,
    'marginTop': marginTop,
    'marginBottom': marginBottom,
    'paragraphGap': paragraphGap,
    if (paragraphGapOverride || paragraphGap != 12)
      'paragraphGapOverride': paragraphGapOverride,
    if (catalogueReversed) 'catalogueReversed': true,
    'indent': indent,
    'indentCount': indentCount,
    'justify': justify,
    'avoidWidowsOrphans': avoidWidowsOrphans,
    if (chineseConversion.explicit) 'chineseConversion': chineseConversion.name,
    if (compressPunctuation) 'compressPunctuation': true,
    'fallbackFont': fallbackFont,
    'italic': italic,
    'tapPaging': tapPaging,
    'tapBothSidesNext': tapBothSidesNext,
    'volumePaging': volumePaging,
    'brightness': brightness,
    'autoScrollSpeed': autoScrollSpeed,
    'mode': mode.name,
    'verticalLatinOrientation': verticalLatinOrientation.name,
    'tapLayout': tapLayout.name,
    'tapGrid': [for (final action in tapGrid) action.name],
    'previousKeys': previousKeys,
    'nextKeys': nextKeys,
    'edgeBrightness': edgeBrightness,
    'pageEffect': pageEffect.name,
    'pageSpeed': pageSpeed.name,
    'hideSystemStatus': hideSystemStatus,
    'showStatusInfo': showStatusInfo,
    'chapterEntrance': chapterEntrance,
    if (preDownloadAhead != 1) 'preDownloadAhead': preDownloadAhead,
    if (preDownloadBehind != 0) 'preDownloadBehind': preDownloadBehind,
    'nightTextBrightness': nightTextBrightness,
    'letterSpacing': letterSpacing,
    'textWeight': textWeight.name,
    if (textShadow) ...{
      'textShadow': true,
      'shadowRadius': shadowRadius,
      'shadowDx': shadowDx,
      'shadowDy': shadowDy,
      'shadowOpacity': shadowOpacity,
    },
    if (underline != ReaderTextUnderline.none) ...{
      'underline': underline.name,
      'underlineThickness': underlineThickness,
    },
    'titleScale': titleScale,
    if (!titleSizeRelative) ...{
      'titleSizeRelative': false,
      'titleSize': titleSize,
    },
    if (titleDivider) 'titleDivider': true,
    'titleWeight': titleWeight.name,
    'titlePosition': titlePosition.name,
    'titleTopSpacing': titleTopSpacing,
    'titleBottomSpacing': titleBottomSpacing,
    'pagedChapterHeading': pagedChapterHeading,
    'imageTap': imageTap.name,
    if (imageMaxHeightRatio != 1) 'imageMaxHeightRatio': imageMaxHeightRatio,
    if (imageNightMode != ReaderImageNightMode.none) ...{
      'imageNightMode': imageNightMode.name,
      'imageNightDim': imageNightDim,
    },
    'statusSideInset': statusSideInset,
    'statusFontSize': statusFontSize,
    'statusTopOffset': statusTopOffset,
    if (backgroundImage != null) 'backgroundImage': backgroundImage,
    'backgroundOpacity': backgroundOpacity,
    'backgroundFit': backgroundFit.name,
    'headerTips': [for (final tip in headerTips) tip.toJson()],
    'footerTips': [for (final tip in footerTips) tip.toJson()],
    if (tipWeight != ReaderTextWeight.regular) 'tipWeight': tipWeight.name,
    if (tipItalic) 'tipItalic': true,
    if (tipDivider) 'tipDivider': true,
    'headerPadding': [
      headerPadding.left,
      headerPadding.top,
      headerPadding.right,
      headerPadding.bottom,
    ],
    'footerPadding': [
      footerPadding.left,
      footerPadding.top,
      footerPadding.right,
      footerPadding.bottom,
    ],
    'dockActions': dockActions,
  };
  factory ReaderPreferences.fromJson(Map<String, dynamic> json) {
    const defaults = ReaderPreferences();
    double number(String key, double min, double max, double fallback) {
      final value = json[key];
      if (value == null) return fallback;
      if (value is! num || !value.isFinite || value < min || value > max) {
        throw const FormatException('阅读偏好数值超出范围');
      }
      return value.toDouble();
    }

    for (final key in [
      'indent',
      'justify',
      'avoidWidowsOrphans',
      'italic',
      'tapPaging',
      'tapBothSidesNext',
      'volumePaging',
      'edgeBrightness',
      'hideSystemStatus',
      'showStatusInfo',
      'chapterEntrance',
      'paragraphGapOverride',
      'catalogueReversed',
    ]) {
      if (json[key] != null && json[key] is! bool) {
        throw const FormatException('阅读偏好格式有误');
      }
    }
    if (json['fallbackFont'] != null &&
        !validFontChoice(json['fallbackFont'])) {
      throw const FormatException('补字字体记录有误');
    }
    if (json['backgroundImage'] != null &&
        !validBackgroundId(json['backgroundImage'])) {
      throw const FormatException('阅读背景记录有误');
    }
    final rawTheme = json['theme'];
    if (rawTheme != null && rawTheme is! Map) {
      throw const FormatException('阅读主题记录有误');
    }
    final theme = rawTheme is Map
        ? ReaderThemeSelection.fromJson(Map<String, dynamic>.from(rawTheme))
        : null;
    final previousKeys = _pageKeys(json['previousKeys']);
    return ReaderPreferences(
      paper: ReaderPaper.values.firstWhere(
        (p) => p.name == (json['paper'] ?? 'system'),
        // 旧版本曾保存预设 1–5，移除后回退到跟随外观，避免整条偏好解析失败。
        orElse: () => ReaderPaper.system,
      ),
      theme: theme,
      nightLook: json['nightLook'] == null
          ? null
          : ReaderLook.fromJson(json['nightLook'] as Map<String, dynamic>),
      dayShelf: [
        for (final item in json['dayShelf'] as List? ?? const [])
          ReaderLook.fromJson(item as Map<String, dynamic>),
      ],
      nightShelf: [
        for (final item in json['nightShelf'] as List? ?? const [])
          ReaderLook.fromJson(item as Map<String, dynamic>),
      ],
      recentLooks: [
        for (final look
            in (json['recentLooks'] as List? ?? const [])
                .whereType<Map<String, dynamic>>()
                .take(5))
          ReaderLook.fromJson(look),
      ],
      themeMode: _readerEnum(
        ReaderThemeMode.values,
        json['themeMode'],
        ReaderThemeMode.follow,
      ),
      margin: number('margin', 0, 200, defaults.margin),
      marginLeft: json['marginLeft'] == null
          ? null
          : number('marginLeft', 0, 200, defaults.margin),
      marginRight: json['marginRight'] == null
          ? null
          : number('marginRight', 0, 200, defaults.margin),
      marginTop: number('marginTop', 0, 200, defaults.marginTop),
      marginBottom: number('marginBottom', 0, 200, defaults.marginBottom),
      paragraphGap: number('paragraphGap', 0, 32, 12),
      paragraphGapOverride:
          json['paragraphGapOverride'] as bool? ??
          number('paragraphGap', 0, 32, 12) != 12,
      catalogueReversed: json['catalogueReversed'] == true,
      indentCount: json['indentCount'] == null
          ? (json['indent'] == null
                ? defaults.indentCount
                : (json['indent'] == true ? 2 : 0))
          : number(
              'indentCount',
              0,
              4,
              defaults.indentCount.toDouble(),
            ).toInt(),
      justify: json['justify'] as bool? ?? defaults.justify,
      avoidWidowsOrphans: json['avoidWidowsOrphans'] as bool? ?? false,
      compressPunctuation: json['compressPunctuation'] == true,
      chineseConversion: json['chineseConversion'] == null
          ? defaults.chineseConversion
          : ReaderChineseConversion.fromLegacyValue(json['chineseConversion']),
      fallbackFont: json['fallbackFont'] as String? ?? 'system',
      italic: json['italic'] == true,
      tapPaging: json['tapPaging'] as bool? ?? defaults.tapPaging,
      tapBothSidesNext: json['tapBothSidesNext'] == true,
      volumePaging: json['volumePaging'] == true,
      brightness: json['brightness'] == null
          ? null
          : number('brightness', 0, 1, 1),
      nightTextBrightness: number('nightTextBrightness', .35, 1, .82),
      letterSpacing: number('letterSpacing', -.5, 3, .1),
      textWeight: _readerEnum(
        ReaderTextWeight.values,
        json['textWeight'],
        ReaderTextWeight.regular,
      ),
      textShadow: json['textShadow'] == true,
      shadowRadius: number('shadowRadius', 0, 12, 3),
      shadowDx: number('shadowDx', -6, 6, 0),
      shadowDy: number('shadowDy', -6, 6, 1),
      shadowOpacity: number('shadowOpacity', 0, 1, .35),
      underline: ReaderTextUnderline.fromName(json['underline']),
      underlineThickness: number('underlineThickness', .5, 3, 1),
      titleScale: number('titleScale', .6, 2.5, 1.2),
      titleSizeRelative: json['titleSizeRelative'] != false,
      titleSize: number('titleSize', 10, 40, 22),
      titleDivider: json['titleDivider'] == true,
      titleWeight: _readerEnum(
        ReaderTextWeight.values,
        json['titleWeight'],
        ReaderTextWeight.bold,
      ),
      titlePosition: _readerEnum(
        ReaderTitlePosition.values,
        json['titlePosition'],
        defaults.titlePosition,
      ),
      titleTopSpacing: number(
        'titleTopSpacing',
        0,
        200,
        defaults.titleTopSpacing,
      ),
      titleBottomSpacing: number('titleBottomSpacing', 0, 200, 28),
      pagedChapterHeading:
          json['pagedChapterHeading'] as bool? ?? defaults.pagedChapterHeading,
      imageNightMode: ReaderImageNightMode.fromName(json['imageNightMode']),
      imageNightDim: number('imageNightDim', 0, 1, .35),
      imageMaxHeightRatio: number('imageMaxHeightRatio', .3, 1, 1),
      imageTap: _readerEnum(
        ReaderImageTap.values,
        json['imageTap'],
        ReaderImageTap.open,
      ),
      statusSideInset: number('statusSideInset', 0, 96, 0),
      statusFontSize: number('statusFontSize', 9, 18, 12),
      statusTopOffset: number('statusTopOffset', -8, 24, 0),
      backgroundImage: json['backgroundImage'] as String?,
      backgroundOpacity: number('backgroundOpacity', .05, 1, .18),
      backgroundFit: (json['backgroundFit'] ?? 'cover') == 'contain'
          ? BoxFit.contain
          : BoxFit.cover,
      autoScrollSpeed: number('autoScrollSpeed', 8, 80, 24),
      mode: _readerEnum(ReaderMode.values, json['mode'], defaults.mode),
      verticalLatinOrientation: _readerEnum(
        ReaderVerticalLatinOrientation.values,
        json['verticalLatinOrientation'],
        ReaderVerticalLatinOrientation.rotated,
      ),
      tapLayout: _readerEnum(
        ReaderTapLayout.values,
        json['tapLayout'],
        ReaderTapLayout.standard,
      ),
      tapGrid: ReaderTapAction.readGrid(json['tapGrid']),
      previousKeys: previousKeys,
      nextKeys: _pageKeys(
        json['nextKeys'],
      ).where((code) => !previousKeys.contains(code)).toList(),
      edgeBrightness: json['edgeBrightness'] == true,
      hideSystemStatus: json['hideSystemStatus'] == true,
      showStatusInfo: json['showStatusInfo'] != false,
      chapterEntrance: json['chapterEntrance'] == true,
      preDownloadAhead: number('preDownloadAhead', 0, 20, 1).toInt(),
      preDownloadBehind: number('preDownloadBehind', 0, 10, 0).toInt(),
      pageEffect: ReaderPageEffect.values.firstWhere(
        (effect) => effect.name == (json['pageEffect'] ?? 'staggered'),
        orElse: () => ReaderPageEffect.staggered,
      ),
      pageSpeed: _readerEnum(
        ReaderPageSpeed.values,
        json['pageSpeed'],
        ReaderPageSpeed.normal,
      ),
      headerTips: _readerTipsFromJson(json['headerTips']),
      tipWeight: _readerEnum(
        ReaderTextWeight.values,
        json['tipWeight'],
        ReaderTextWeight.regular,
      ),
      tipItalic: json['tipItalic'] == true,
      tipDivider: json['tipDivider'] == true,
      footerTips: _readerTipsFromJson(json['footerTips']),
      headerPadding: _edgeInsetsFromJson(json['headerPadding']) ??
          defaults.headerPadding,
      footerPadding: _edgeInsetsFromJson(json['footerPadding']) ??
          defaults.footerPadding,
      dockActions: _dockActionsFromJson(json['dockActions']),
    );
  }

  /// 四个值都必须是有限数字，否则返回 null 让调用方沿用默认值。
  /// 原实现遇到 `[null, "x", ...]` 这类脏数据会返回 [EdgeInsets.zero]，
  /// 让页眉页脚直接贴到屏幕边缘。
  static EdgeInsets? _edgeInsetsFromJson(Object? raw) {
    if (raw is! List || raw.length < 4) return null;
    final values = <double>[];
    for (var i = 0; i < 4; i++) {
      final item = raw[i];
      if (item is! num || !item.isFinite) return null;
      values.add(item.toDouble());
    }
    return EdgeInsets.fromLTRB(values[0], values[1], values[2], values[3]);
  }

  static List<String> _dockActionsFromJson(Object? raw) {
    if (raw is List) {
      final ids = <String>[
        for (final item in raw)
          if (item is String && item.isNotEmpty) item,
      ];
      if (ids.isNotEmpty) {
        return List<String>.unmodifiable(ids.take(maxDockActions));
      }
    }
    return defaultDockActions;
  }

  static List<ReaderTip> _readerTipsFromJson(Object? raw) {
    if (raw is! List) {
      return const [ReaderTip.none, ReaderTip.none, ReaderTip.none];
    }
    final tips = <ReaderTip>[
      for (final item in raw)
        item is Map<String, dynamic>
            ? ReaderTip.fromJson(item)
            : ReaderTip.none,
    ];
    while (tips.length < 3) {
      tips.add(ReaderTip.none);
    }
    return List<ReaderTip>.unmodifiable(tips.take(3));
  }

  static ReaderPreferences fromRecord(Object? record) {
    try {
      return ReaderPreferences.fromJson(jsonDecode(record as String));
    } catch (_) {
      return ReaderPreferences.initial();
    }
  }

  ReaderPreferences copyWith({
    ReaderLook? nightLook,
    List<ReaderLook>? recentLooks,
    List<ReaderLook>? dayShelf,
    List<ReaderLook>? nightShelf,
    ReaderThemeMode? themeMode,
    ReaderPaper? paper,
    ReaderThemeSelection? theme,
    bool clearTheme = false,
    bool clearThemeImage = false,
    double? margin,
    double? marginLeft,
    double? marginRight,
    double? marginTop,
    double? marginBottom,
    double? paragraphGap,
    bool? paragraphGapOverride,
    bool? catalogueReversed,
    int? indentCount,
    bool? indent,
    bool? justify,
    bool? avoidWidowsOrphans,
    ReaderChineseConversion? chineseConversion,
    bool? compressPunctuation,
    String? fallbackFont,
    bool? italic,
    bool? tapPaging,
    bool? tapBothSidesNext,
    bool? volumePaging,
    double? brightness,
    bool systemBrightness = false,
    double? autoScrollSpeed,
    ReaderMode? mode,
    ReaderVerticalLatinOrientation? verticalLatinOrientation,
    ReaderTapLayout? tapLayout,
    List<ReaderTapAction>? tapGrid,
    List<int>? previousKeys,
    List<int>? nextKeys,
    bool? edgeBrightness,
    ReaderPageEffect? pageEffect,
    ReaderPageSpeed? pageSpeed,
    bool? hideSystemStatus,
    bool? showStatusInfo,
    bool? chapterEntrance,
    int? preDownloadAhead,
    int? preDownloadBehind,
    double? nightTextBrightness,
    double? letterSpacing,
    ReaderTextWeight? textWeight,
    bool? textShadow,
    double? shadowRadius,
    double? shadowDx,
    double? shadowDy,
    double? shadowOpacity,
    ReaderTextUnderline? underline,
    double? underlineThickness,
    double? titleScale,
    bool? titleSizeRelative,
    double? titleSize,
    bool? titleDivider,
    ReaderTextWeight? titleWeight,
    ReaderTitlePosition? titlePosition,
    double? titleTopSpacing,
    double? titleBottomSpacing,
    bool? pagedChapterHeading,
    ReaderImageTap? imageTap,
    ReaderImageNightMode? imageNightMode,
    double? imageNightDim,
    double? imageMaxHeightRatio,
    double? statusSideInset,
    double? statusFontSize,
    double? statusTopOffset,
    String? backgroundImage,
    bool clearBackground = false,
    double? backgroundOpacity,
    BoxFit? backgroundFit,
    List<ReaderTip>? headerTips,
    List<ReaderTip>? footerTips,
    ReaderTextWeight? tipWeight,
    bool? tipItalic,
    bool? tipDivider,
    List<String>? dockActions,
    EdgeInsets? headerPadding,
    EdgeInsets? footerPadding,
  }) => ReaderPreferences(
    nightLook: nightLook ?? this.nightLook,
    recentLooks: recentLooks ?? this.recentLooks,
    dayShelf: dayShelf ?? this.dayShelf,
    nightShelf: nightShelf ?? this.nightShelf,
    themeMode: themeMode ?? this.themeMode,
    paper: paper ?? this.paper,
    theme: clearTheme || (paper != null && theme == null)
        ? null
        : clearThemeImage
        ? (theme ?? this.theme)?.withoutImage
        : theme ?? this.theme,
    margin: margin ?? this.margin,
    marginLeft: marginLeft ?? (margin ?? this.marginLeft),
    marginRight: marginRight ?? (margin ?? this.marginRight),
    marginTop: marginTop ?? this.marginTop,
    marginBottom: marginBottom ?? this.marginBottom,
    paragraphGap: paragraphGap ?? this.paragraphGap,
    paragraphGapOverride: paragraphGapOverride ?? this.paragraphGapOverride,
    catalogueReversed: catalogueReversed ?? this.catalogueReversed,
    indentCount:
        indentCount ?? (indent == null ? this.indentCount : (indent ? 2 : 0)),
    justify: justify ?? this.justify,
    avoidWidowsOrphans: avoidWidowsOrphans ?? this.avoidWidowsOrphans,
    chineseConversion: chineseConversion ?? this.chineseConversion,
    compressPunctuation: compressPunctuation ?? this.compressPunctuation,
    fallbackFont: fallbackFont ?? this.fallbackFont,
    italic: italic ?? this.italic,
    tapPaging: tapPaging ?? this.tapPaging,
    tapBothSidesNext: tapBothSidesNext ?? this.tapBothSidesNext,
    volumePaging: volumePaging ?? this.volumePaging,
    brightness: systemBrightness ? null : brightness ?? this.brightness,
    autoScrollSpeed: autoScrollSpeed ?? this.autoScrollSpeed,
    mode: mode ?? this.mode,
    verticalLatinOrientation:
        verticalLatinOrientation ?? this.verticalLatinOrientation,
    tapLayout: tapLayout ?? this.tapLayout,
    tapGrid: tapGrid ?? this.tapGrid,
    previousKeys: previousKeys ?? this.previousKeys,
    nextKeys: nextKeys ?? this.nextKeys,
    edgeBrightness: edgeBrightness ?? this.edgeBrightness,
    pageEffect: pageEffect ?? this.pageEffect,
    pageSpeed: pageSpeed ?? this.pageSpeed,
    hideSystemStatus: hideSystemStatus ?? this.hideSystemStatus,
    showStatusInfo: showStatusInfo ?? this.showStatusInfo,
    chapterEntrance: chapterEntrance ?? this.chapterEntrance,
    preDownloadAhead: preDownloadAhead ?? this.preDownloadAhead,
    preDownloadBehind: preDownloadBehind ?? this.preDownloadBehind,
    nightTextBrightness: nightTextBrightness ?? this.nightTextBrightness,
    letterSpacing: letterSpacing ?? this.letterSpacing,
    textWeight: textWeight ?? this.textWeight,
    textShadow: textShadow ?? this.textShadow,
    shadowRadius: shadowRadius ?? this.shadowRadius,
    shadowDx: shadowDx ?? this.shadowDx,
    shadowDy: shadowDy ?? this.shadowDy,
    shadowOpacity: shadowOpacity ?? this.shadowOpacity,
    underline: underline ?? this.underline,
    underlineThickness: underlineThickness ?? this.underlineThickness,
    titleScale: titleScale ?? this.titleScale,
    titleSizeRelative: titleSizeRelative ?? this.titleSizeRelative,
    titleSize: titleSize ?? this.titleSize,
    titleDivider: titleDivider ?? this.titleDivider,
    titleWeight: titleWeight ?? this.titleWeight,
    titlePosition: titlePosition ?? this.titlePosition,
    titleTopSpacing: titleTopSpacing ?? this.titleTopSpacing,
    titleBottomSpacing: titleBottomSpacing ?? this.titleBottomSpacing,
    pagedChapterHeading: pagedChapterHeading ?? this.pagedChapterHeading,
    imageTap: imageTap ?? this.imageTap,
    imageNightMode: imageNightMode ?? this.imageNightMode,
    imageNightDim: imageNightDim ?? this.imageNightDim,
    imageMaxHeightRatio: imageMaxHeightRatio ?? this.imageMaxHeightRatio,
    statusSideInset: statusSideInset ?? this.statusSideInset,
    statusFontSize: statusFontSize ?? this.statusFontSize,
    statusTopOffset: statusTopOffset ?? this.statusTopOffset,
    backgroundImage: clearBackground
        ? null
        : backgroundImage ?? this.backgroundImage,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    backgroundFit: backgroundFit ?? this.backgroundFit,
    headerTips: headerTips ?? this.headerTips,
    footerTips: footerTips ?? this.footerTips,
    tipWeight: tipWeight ?? this.tipWeight,
    tipItalic: tipItalic ?? this.tipItalic,
    tipDivider: tipDivider ?? this.tipDivider,
    dockActions: dockActions ?? this.dockActions,
    headerPadding: headerPadding ?? this.headerPadding,
    footerPadding: footerPadding ?? this.footerPadding,
  );

  /// A book can keep its typography while interaction and device settings
  /// continue to follow the shared reader. Explicit null margins stay null.
  ReaderPreferences withLayoutOf(ReaderPreferences layout) => ReaderPreferences(
    nightLook: layout.nightLook,
    recentLooks: layout.recentLooks,
    dayShelf: layout.dayShelf,
    nightShelf: layout.nightShelf,
    themeMode: layout.themeMode,
    paper: layout.paper,
    theme: layout.theme,
    margin: layout.margin,
    marginLeft: layout.marginLeft,
    marginRight: layout.marginRight,
    marginTop: layout.marginTop,
    marginBottom: layout.marginBottom,
    paragraphGap: layout.paragraphGap,
    paragraphGapOverride: layout.paragraphGapOverride,
    catalogueReversed: catalogueReversed,
    indentCount: layout.indentCount,
    justify: layout.justify,
    avoidWidowsOrphans: layout.avoidWidowsOrphans,
    chineseConversion: layout.chineseConversion,
    compressPunctuation: compressPunctuation,
    fallbackFont: layout.fallbackFont,
    italic: layout.italic,
    mode: layout.mode,
    verticalLatinOrientation: layout.verticalLatinOrientation,
    nightTextBrightness: layout.nightTextBrightness,
    letterSpacing: layout.letterSpacing,
    textWeight: layout.textWeight,
    textShadow: layout.textShadow,
    shadowRadius: layout.shadowRadius,
    shadowDx: layout.shadowDx,
    shadowDy: layout.shadowDy,
    shadowOpacity: layout.shadowOpacity,
    underline: layout.underline,
    underlineThickness: layout.underlineThickness,
    titleScale: layout.titleScale,
    titleSizeRelative: layout.titleSizeRelative,
    titleSize: layout.titleSize,
    titleDivider: layout.titleDivider,
    titleWeight: layout.titleWeight,
    titlePosition: layout.titlePosition,
    titleTopSpacing: layout.titleTopSpacing,
    titleBottomSpacing: layout.titleBottomSpacing,
    pagedChapterHeading: layout.pagedChapterHeading,
    backgroundImage: layout.backgroundImage,
    backgroundOpacity: layout.backgroundOpacity,
    backgroundFit: layout.backgroundFit,
    tapPaging: tapPaging,
    tapBothSidesNext: tapBothSidesNext,
    volumePaging: volumePaging,
    brightness: brightness,
    autoScrollSpeed: autoScrollSpeed,
    tapLayout: tapLayout,
    tapGrid: tapGrid,
    previousKeys: previousKeys,
    nextKeys: nextKeys,
    edgeBrightness: edgeBrightness,
    pageEffect: pageEffect,
    pageSpeed: pageSpeed,
    imageTap: imageTap,
    imageNightMode: imageNightMode,
    imageNightDim: imageNightDim,
    imageMaxHeightRatio: imageMaxHeightRatio,
    hideSystemStatus: hideSystemStatus,
    showStatusInfo: showStatusInfo,
    chapterEntrance: chapterEntrance,
    preDownloadAhead: preDownloadAhead,
    preDownloadBehind: preDownloadBehind,
    statusSideInset: statusSideInset,
    statusFontSize: statusFontSize,
    statusTopOffset: statusTopOffset,
    headerTips: headerTips,
    footerTips: footerTips,
    tipWeight: tipWeight,
    tipItalic: tipItalic,
    tipDivider: tipDivider,
    headerPadding: headerPadding,
    footerPadding: footerPadding,
    dockActions: dockActions,
  );
}
