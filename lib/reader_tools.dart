import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_ui.dart';
import 'app_interactions.dart';
import 'catalog.dart';
import 'library_state.dart';
import 'publisher_fonts.dart';
import 'reader_annotation_editor.dart';
import 'reader_bookmark_excerpt.dart';
import 'local_platform.dart';
import 'reader_preferences.dart';
import 'chinese_conversion.dart';
import 'reader_appearance.dart';
import 'reader_theme_picker.dart';
import 'reader_theme_shelf.dart';
import 'reader_theme_presets.dart';
import 'font_settings_page.dart';
import 'reader_header_footer_page.dart';
import 'glass_choices.dart';
import 'setting_menu.dart';
import 'local_books.dart' show isLocalBook;
import 'reader_languages.dart';
import 'reader_tip.dart';
import 'bookmark_categories.dart';
import 'replace_rules/replace_rule_store.dart';
import 'replace_rules/replace_rules_page.dart';
import 'replace_rules/effective_replaces_sheet.dart';

class _ReaderKeyRecorder extends StatefulWidget {
  const _ReaderKeyRecorder({required this.previous});
  final bool previous;

  @override
  State<_ReaderKeyRecorder> createState() => _ReaderKeyRecorderState();
}

class _ReaderKeyRecorderState extends State<_ReaderKeyRecorder> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _capture();
  }

  Future<void> _capture() async {
    try {
      final code = await LocalPlatform.readerControls.invokeMethod<int>(
        'capturePageKey',
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, code);
      }
    } catch (_) {
      if (mounted) setState(() => _error = '按键录入不可用，请关闭后重试');
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ArchiveSection(
          title: widget.previous ? '录入上一页按键' : '录入下一页按键',
          code: 'READER / PAGE KEY',
        ),
        AppText(_error ?? '按下并松开一个实体键。同一按键重新录入后使用新的方向，系统返回键不参与绑定。'),
        GlassTextButton(
          onPressed: () => Navigator.pop(context),
          child: const AppText('取消'),
        ),
      ],
    ),
  );
}

sealed class ReaderToolAction {
  const ReaderToolAction();
}

class ReaderSeekProgress extends ReaderToolAction {
  const ReaderSeekProgress(this.fraction);
  final double fraction;
}

class ReaderSeekBookProgress extends ReaderToolAction {
  const ReaderSeekBookProgress(this.chapter, this.fraction);
  final int chapter;
  final double fraction;
}

class ReaderOpenBookmark extends ReaderToolAction {
  const ReaderOpenBookmark(this.bookmark);
  final ReaderBookmark bookmark;
}

class ReaderEnterFocus extends ReaderToolAction {
  const ReaderEnterFocus();
}

class ReaderOpenFind extends ReaderToolAction {
  const ReaderOpenFind();
}

class ReaderStartAutoScroll extends ReaderToolAction {
  const ReaderStartAutoScroll();
}

class ReaderOpenIllustrations extends ReaderToolAction {
  const ReaderOpenIllustrations();
}

class ReaderOpenHandoff extends ReaderToolAction {
  const ReaderOpenHandoff();
}

class ReaderOpenListening extends ReaderToolAction {
  const ReaderOpenListening();
}

/// The chapter drawer owns scrubbing and text navigation; settings only owns
/// typography, behavior, bookmarks and audio.
class ReaderChapterProgress extends StatefulWidget {
  const ReaderChapterProgress({
    super.key,
    required this.position,
    required this.onSeek,
    required this.onFind,
    this.onPreview,
    this.onCommitted,
    this.onPreviewChanged,
    this.compact = false,
    this.chapterLabel,
    this.onPrevious,
    this.onNext,
    this.progressFraction,
  });
  final ReadingPosition? position;
  final ValueChanged<double> onSeek;
  final VoidCallback onFind;
  final ValueChanged<double>? onPreview, onCommitted;
  final ValueChanged<bool>? onPreviewChanged;
  final bool compact;
  final String? chapterLabel;
  final VoidCallback? onPrevious, onNext;

  /// New compact usage may adapt source coordinates; the legacy drawer keeps
  /// its saved pixel fraction and does not require a source anchor.
  final double? progressFraction;
  @override
  State<ReaderChapterProgress> createState() => _ReaderChapterProgressState();
}

class _ReaderChapterProgressState extends State<ReaderChapterProgress> {
  bool _adjusting = false;
  final _hint = OverlayPortalController();
  final _hintLink = LayerLink();
  late final _preview = ValueNotifier<double>(
    widget.progressFraction ?? widget.position?.fraction ?? 0,
  );

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  Widget _progressHint(BuildContext context) => Positioned(
    left: 0,
    top: 0,
    child: CompositedTransformFollower(
      link: _hintLink,
      showWhenUnlinked: false,
      targetAnchor: Alignment.topCenter,
      followerAnchor: Alignment.bottomCenter,
      offset: const Offset(0, -10),
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width - 32,
            ),
            child: ValueListenableBuilder<double>(
              valueListenable: _preview,
              builder: (context, value, _) => LiquidGlass(
                key: const ValueKey('reader-progress-drag-hint'),
                radius: 24,
                blur: GlassAppearance.of(context).blur,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: AppText(
                        '${widget.chapterLabel ?? '本章'} · ${(value * 100).round()}%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => widget.compact
      ? ControlMaterialScope.chrome(
          child: OverlayPortal(
            controller: _hint,
            overlayChildBuilder: _progressHint,
            child: CompositedTransformTarget(
              link: _hintLink,
              child: LiquidGlass(
                radius: 24,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    GlassIconButton(
                      key: const ValueKey('reader-previous-chapter'),
                      icon: CupertinoIcons.backward_end,
                      label: '上一章',
                      liveGlass: false,
                      transparent: true,
                      haptic: HapticCue.pageTurn,
                      onPressed: widget.onPrevious,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ReaderValueSlider(
                        sliderKey: const ValueKey(
                          'reader-chrome-progress-slider',
                        ),
                        label: '本章进度',
                        inline: true,
                        showLabels: false,
                        value:
                            widget.progressFraction ??
                            widget.position?.fraction ??
                            0,
                        reconcileValue: widget.progressFraction != null,
                        min: 0,
                        max: 1,
                        divisions: 500,
                        hapticSteps: 100,
                        format: (value) => '${(value * 100).round()}%',
                        onPreview: (value) {
                          _preview.value = value;
                          widget.onPreview?.call(value);
                        },
                        onCommitted:
                            widget.position == null &&
                                widget.progressFraction == null
                            ? null
                            : widget.onCommitted ?? widget.onSeek,
                        onInteractionChanged: (active) {
                          if (active) {
                            _preview.value =
                                widget.progressFraction ??
                                widget.position?.fraction ??
                                0;
                            _hint.show();
                          } else {
                            _hint.hide();
                          }
                          widget.onPreviewChanged?.call(active);
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    GlassIconButton(
                      key: const ValueKey('reader-next-chapter'),
                      icon: CupertinoIcons.forward_end,
                      label: '下一章',
                      liveGlass: false,
                      transparent: true,
                      haptic: HapticCue.pageTurn,
                      onPressed: widget.onNext,
                    ),
                  ],
                ),
              ),
            ),
          ),
        )
      : Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomPaint(
                painter: _AdjustmentPlate(
                  _adjusting
                      ? Theme.of(
                          context,
                        ).colorScheme.surface.withValues(alpha: .98)
                      : Colors.transparent,
                ),
                child: ReaderValueSlider(
                  sliderKey: const ValueKey('reader-progress-slider'),
                  label: '本章进度',
                  value: widget.position?.fraction ?? 0,
                  min: 0,
                  max: 1,
                  divisions: 500,
                  hapticSteps: 100,
                  format: (v) => '${(v * 100).round()}%',
                  onPreview: widget.onPreview,
                  onCommitted: widget.position == null
                      ? null
                      : widget.onCommitted ?? widget.onSeek,
                  onInteractionChanged: (active) {
                    setState(() => _adjusting = active);
                    widget.onPreviewChanged?.call(active);
                  },
                ),
              ),
              Visibility(
                visible: !_adjusting,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        GlassTextButton(
                          onPressed: widget.position == null
                              ? null
                              : () => widget.onSeek(0),
                          child: const AppText('回到章首'),
                        ),
                        GlassTextButton(
                          onPressed: widget.position == null
                              ? null
                              : () => widget.onSeek(1),
                          child: const AppText('跳至章末'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    GlassTextButton(
                      key: const ValueKey('reader-open-find'),
                      onPressed: widget.position == null ? null : widget.onFind,
                      child: const AppText('章内查找'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
}

/// A bounded settings sheet. Typography drafts preview the article while
/// preferences are committed once, when the gesture ends.
enum ReaderToolsScope { all, appearance, listening, operations, bookmarks }

class ReaderTools extends StatefulWidget {
  const ReaderTools({
    super.key,
    required this.pausedReplaceIds,
    required this.novel,
    required this.state,
    required this.position,
    required this.onAddBookmark,
    required this.onFontSize,
    required this.onLineHeight,
    required this.onReset,
    this.initialBookmarks = false,
    this.onFontPreview,
    this.onLineHeightPreview,
    this.onPreviewChanged,
    this.onPreferencesChanged,
    this.onIllustrations,
    this.listeningBuilder,
    this.initialTab,
    this.scope = ReaderToolsScope.all,
    this.canHandoff = false,
    this.onStyleScopeChanged,
    this.onReaderTypefaceChanged,
    this.onUsePublisherFont,
    this.languages = const {},
    this.onHiddenLanguagesChanged,
    this.rangeContextResolver,
  });
  final Novel novel;
  final ValueNotifier<Set<String>> pausedReplaceIds;
  final LibraryState state;
  final ReadingPosition? position;
  final Future<ReaderBookmark?> Function() onAddBookmark;
  final ValueChanged<double> onFontSize;
  final ValueChanged<double> onLineHeight;
  final VoidCallback onReset;
  final VoidCallback? onIllustrations;
  final bool initialBookmarks;
  final WidgetBuilder? listeningBuilder;
  final String? initialTab;
  final ReaderToolsScope scope;
  final bool canHandoff;
  final ValueChanged<double>? onFontPreview, onLineHeightPreview;
  final ValueChanged<bool>? onPreviewChanged;
  final void Function(ReaderPreferences, bool persist)? onPreferencesChanged;
  final Future<void> Function(bool)? onStyleScopeChanged;
  final Future<void> Function(String)? onReaderTypefaceChanged;
  final Future<void> Function(bool)? onUsePublisherFont;
  final Set<String> languages;
  final Future<void> Function(Set<String>, {String? onlyLanguage})?
  onHiddenLanguagesChanged;
  final ReaderAnnotationContextResolver? rangeContextResolver;

  @override
  State<ReaderTools> createState() => _ReaderToolsState();
}

class _ReaderControlsChanges extends ChangeNotifier {
  void refresh() => notifyListeners();
}

class _ReaderToolsState extends State<ReaderTools>
    with SingleTickerProviderStateMixin {
  final _controlsChanges = _ReaderControlsChanges();
  final _bodyKey = GlobalKey();
  late final AnimationController _expand;
  Rect? _categoryOrigin;

  @override
  void initState() {
    super.initState();
    _expand = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1,
    );
    widget.state.readerSettingsChanges.addListener(_settingsChanged);
    if (widget.scope == ReaderToolsScope.listening) {
      _category = 'listening';
    } else if (widget.scope == ReaderToolsScope.operations) {
      _category = 'turn';
    } else if (widget.scope == ReaderToolsScope.bookmarks) {
      _category = 'bookmarks';
    } else if (widget.initialTab != null || widget.initialBookmarks) {
      _category = switch (widget.initialTab) {
        'listening' => 'listening',
        'behavior' => 'turn',
        'layout' => 'page',
        'screen' => 'page',
        'font' || 'paragraph' => 'body',
        final String category => category,
        _ => 'bookmarks',
      };
    }
  }

  void _settingsChanged() {
    // The active slider owns its draft; the other controls are hidden during
    // article preview. Catch them up once on release instead of rebuilding
    // every glass choice for every pointer sample.
    if (_activeAdjustment == null) _controlsChanges.refresh();
  }

  @override
  void didUpdateWidget(ReaderTools oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.readerSettingsChanges.removeListener(_settingsChanged);
      widget.state.readerSettingsChanges.addListener(_settingsChanged);
    }
  }

  @override
  void dispose() {
    widget.state.readerSettingsChanges.removeListener(_settingsChanged);
    _controlsChanges.dispose();
    _expand.dispose();
    super.dispose();
  }

  static const _systemControls = MethodChannel(
    'org.mewx.wenku8/reader_controls',
  );
  late final Future<bool> _floatingNavigation = () async {
    if (!LocalPlatform.android) return false;
    try {
      return (await _systemControls.invokeMapMethod<String, Object?>(
            'navigationCapabilities',
          ))?['systemFloatingNavigation'] ==
          true;
    } catch (_) {
      return false;
    }
  }();
  ReaderPreferences get _readerPreferences =>
      widget.state.readerPreferencesFor(widget.novel.id);
  bool get _appDark =>
      (context.findAncestorWidgetOfExactType<ReaderAppearance>()?.appTheme ??
              Theme.of(context))
          .brightness ==
      Brightness.dark;
  bool get _night => _readerPreferences.usesNight(_appDark);
  ReaderLook get _look => _readerPreferences.lookFor(_night);
  double get _fontSize => widget.state.readerFontSizeFor(widget.novel.id);
  double get _lineHeight => widget.state.readerLineHeightFor(widget.novel.id);
  bool get _replaceRulesEnabled => widget.state.replaceRulesEnabledFor(
    widget.novel.id,
    fallback: ReplaceRuleStore.shared.enabled,
  );
  bool get _replaceRulesOverridden =>
      widget.state.replaceRulesOverriddenFor(widget.novel.id);
  bool _changingScope = false;
  bool _changingLanguages = false;
  String? _category;
  bool _adding = false;
  String? _storageError;
  Key? _activeAdjustment;

  Future<void> _openLegadoThemes(bool night) async {
    final prefs = _readerPreferences;
    final selected = await showJellySheet<ReaderThemeSelection>(
      context: context,
      reduceMotion: widget.state.reduceMotion,
      heightFactor: .92,
      maxWidth: 720,
      builder: (_) => ReaderThemePicker(
        initialNight: night,
        selectedId: prefs.lookFor(_night).theme?.id,
        selectedAccent: prefs.lookFor(_night).accent,
      ),
    );
    if (!mounted || selected == null) return;
    final card = ReaderLook(theme: selected);
    if (_readerPreferences
        .shelf(night)
        .any((item) => item.choiceKey == card.choiceKey)) {
      showNovelFeedback(context, '主题已在列表中');
      return;
    }
    _preferences(_readerPreferences.saveCard(night, card));
    showNovelFeedback(context, '已添加到${night ? '夜间' : '日间'}主题');
  }

  Future<void> _editTapCell(int index) async {
    final grid = _readerPreferences.tapGrid;
    final choices = ReaderTapAction.values.where(
      (action) =>
          action == ReaderTapAction.controls ||
          grid[index] != ReaderTapAction.controls ||
          grid.where((item) => item == ReaderTapAction.controls).length > 1,
    );
    final selected = await showJellySheet<ReaderTapAction>(
      context: context,
      reduceMotion: widget.state.reduceMotion,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ArchiveSection(title: '点按动作', code: 'READER / TAP ACTION'),
              GlassChoiceGroup<ReaderTapAction>(
                name: 'tap-action',
                label: '第 ${index ~/ 3 + 1} 行，第 ${index % 3 + 1} 列',
                value: grid[index],
                options: {for (final action in choices) action: action.label},
                onChanged: (value) => Navigator.pop(sheet, value),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final prefs = _readerPreferences;
    _preferences(
      prefs.copyWith(tapGrid: [...prefs.tapGrid]..[index] = selected),
    );
  }

  Future<void> _recordPageKey(bool previous) async {
    final code = await showJellySheet<int>(
      context: context,
      reduceMotion: widget.state.reduceMotion,
      builder: (_) => _ReaderKeyRecorder(previous: previous),
    );
    await LocalPlatform.readerControls
        .invokeMethod<void>('cancelPageKeyCapture')
        .catchError((Object _) {});
    if (!mounted || code == null) return;
    final prefs = _readerPreferences;
    _preferences(
      prefs.copyWith(
        previousKeys: [
          ...prefs.previousKeys.where((key) => key != code),
          if (previous) code,
        ],
        nextKeys: [
          ...prefs.nextKeys.where((key) => key != code),
          if (!previous) code,
        ],
      ),
    );
  }

  void _preferences(ReaderPreferences value, {bool persist = true}) {
    if (widget.onPreferencesChanged != null) {
      widget.onPreferencesChanged!(value, persist);
    } else {
      unawaited(
        widget.state
            .setReaderPreferences(
              value,
              persist: persist,
              bookId: widget.novel.id,
            )
            .catchError((Object _) {
              if (mounted) showNovelFeedback(context, '阅读偏好保存失败，请重试');
            }),
      );
    }
  }

  Future<void> _changeStyleScope(bool book) async {
    if (_changingScope) return;
    setState(() => _changingScope = true);
    try {
      if (widget.onStyleScopeChanged case final change?) {
        await change(book);
      } else {
        await widget.state.setIndependentReaderStyle(widget.novel.id, book);
      }
    } catch (_) {
      if (mounted) showNovelFeedback(context, '排版范围未保存，请重试');
    } finally {
      if (mounted) setState(() => _changingScope = false);
    }
  }

  Future<void> _showLanguage(String? code) async {
    if (_changingLanguages) return;
    final next = <String>{
      if (code != null)
        for (final language in widget.languages)
          if (language != code) language,
    };
    setState(() => _changingLanguages = true);
    try {
      if (widget.onHiddenLanguagesChanged case final change?) {
        await change(next, onlyLanguage: code);
      } else {
        await widget.state.setHiddenReaderLanguages(
          widget.novel.id,
          next,
          onlyLanguage: code,
        );
      }
    } catch (_) {
      if (mounted) showNovelFeedback(context, '语言显示设置未保存，请重试');
    } finally {
      if (mounted) setState(() => _changingLanguages = false);
    }
  }

  Future<void> _setReplaceRules(bool value) async {
    try {
      await widget.state.setReplaceRulesEnabled(widget.novel.id, value);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) showNovelFeedback(context, '替换净化设置未保存，请重试');
    }
  }

  Future<void> _followGlobalReplaceRules() async {
    try {
      await widget.state.clearReplaceRulesOverride(widget.novel.id);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) showNovelFeedback(context, '替换净化设置未保存，请重试');
    }
  }

  Widget _languageOptions() {
    final hidden = widget.state.hiddenReaderLanguagesFor(widget.novel.id);
    final languages = widget.languages.toList();
    final only = widget.state.onlyReaderLanguageFor(widget.novel.id);
    final visible = languages
        .where((code) => only == null ? !hidden.contains(code) : code == only)
        .toList();
    return Padding(
      key: const ValueKey('reader-book-languages'),
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppText(
            '本书语言',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GlassTextButton(
                key: const ValueKey('reader-language-all'),
                selected: visible.length == languages.length,
                onPressed: _changingLanguages
                    ? null
                    : () => _showLanguage(null),
                child: const AppText('全部语言'),
              ),
              for (final code in languages)
                GlassTextButton(
                  key: ValueKey('reader-language-only-$code'),
                  selected: visible.length == 1 && visible.single == code,
                  onPressed: _changingLanguages
                      ? null
                      : () => _showLanguage(code),
                  child: AppText('仅${readerLanguageLabel(code)}'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  void _preview(Key key, bool active) {
    if (!mounted) return;
    setState(() => _activeAdjustment = active ? key : null);
    widget.onPreviewChanged?.call(active);
  }

  Widget _adjustment(Widget child, [Key? key]) {
    final active = _activeAdjustment != null;
    final visible = !active || key == _activeAdjustment;
    return Visibility(
      visible: visible,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: CustomPaint(
        painter: _AdjustmentPlate(
          active && visible
              ? Theme.of(context).colorScheme.surface.withValues(alpha: .98)
              : Colors.transparent,
        ),
        child: child,
      ),
    );
  }

  Future<void> _add() async {
    if (_adding || widget.position == null) return;
    setState(() {
      _adding = true;
      _storageError = null;
    });
    try {
      final mark = await widget.onAddBookmark();
      if (mounted && mark == null) {
        setState(() => _storageError = '阅读位置正在恢复，请稍后再试');
      }
    } catch (_) {
      if (mounted) setState(() => _storageError = '书签保存失败，请重试');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _editBookmark(ReaderBookmark mark) async {
    setState(() => _storageError = null);
    try {
      await showReaderAnnotationEditor(
        context,
        state: widget.state,
        novelId: widget.novel.id,
        novel: widget.novel,
        bookmark: mark,
        rangeContextResolver: widget.rangeContextResolver,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _storageError = '书签与批注暂时无法打开，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact =
          !constraints.hasBoundedHeight || constraints.maxHeight < 260;
      final detail = _category != null;
      final nested =
          detail &&
          widget.scope != ReaderToolsScope.listening &&
          widget.scope != ReaderToolsScope.operations &&
          widget.scope != ReaderToolsScope.bookmarks;
      final title = widget.scope == ReaderToolsScope.operations
          ? '操作'
          : detail
          ? _categoryTitle(_category!)
          : _rootTitle;
      final body = AnimatedBuilder(
        animation: _controlsChanges,
        builder: (context, _) => KeyedSubtree(
          key: ValueKey('reader-settings-content-${_category ?? 'grid'}'),
          child: switch (_category) {
            null => _categoryGrid(context, compact: compact),
            'bookmarks' => _bookmarks(context),
            'listening' =>
              widget.listeningBuilder?.call(context) ?? const SizedBox.shrink(),
            'screen' => _settingsItems(
              _behaviorItems(context, 'screen'),
              compact: compact,
            ),
            _ => _layout(context, compact: compact, category: _category!),
          },
        ),
      );
      final contents = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _adjustment(
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Row(
                children: [
                  if (nested)
                    GlassIconButton(
                      key: const ValueKey('reader-settings-back'),
                      icon: CupertinoIcons.chevron_back,
                      label: widget.scope == ReaderToolsScope.appearance
                          ? '返回外观分类'
                          : '返回阅读设置分类',
                      onPressed: _returnCategories,
                    )
                  else
                    const SizedBox(width: 10),
                  Expanded(
                    child: ArchiveSection(title: title, code: 'READER / TOOLS'),
                  ),
                  if (_category == 'bookmarks')
                    GlassIconButton(
                      key: const ValueKey('reader-add-bookmark'),
                      icon: CupertinoIcons.add,
                      label: _adding ? '正在保存书签' : '添加当前位置书签',
                      liveGlass: false,
                      transparent: true,
                      onPressed: _adding || widget.position == null
                          ? null
                          : _add,
                    ),
                  GlassIconButton(
                    key: const ValueKey('reader-settings-close'),
                    icon: CupertinoIcons.xmark,
                    label: '关闭$title',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
          ),
          if (compact)
            SizedBox(key: _bodyKey, child: _animatedBody(body))
          else
            Flexible(
              child: SizedBox(key: _bodyKey, child: _animatedBody(body)),
            ),
        ],
      );
      final panel = compact
          ? SingleChildScrollView(
              key: const ValueKey('reader-settings-scroll'),
              primary: false,
              child: contents,
            )
          : contents;
      return PopScope<ReaderToolAction>(
        canPop: !nested,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && nested) {
            _returnCategories();
          }
        },
        child:
            widget.state.reduceMotion || MediaQuery.disableAnimationsOf(context)
            ? panel
            : AnimatedSize(
                duration: const Duration(milliseconds: 320),
                // The sheet itself stays bottom-anchored. Keep its header at
                // the visible top while the body grows; bottom alignment would
                // paint the header above AnimatedSize's clip during expansion.
                alignment: Alignment.topCenter,
                curve: Curves.easeOutCubic,
                child: panel,
              ),
      );
    },
  );

  static const _categories = <(String, String, IconData)>[
    ('body', '正文', CupertinoIcons.textformat),
    ('title', '标题', CupertinoIcons.text_alignleft),
    ('page', '页面', CupertinoIcons.rectangle),
    ('theme', '主题', CupertinoIcons.paintbrush),
    ('replace', '净化', CupertinoIcons.slider_horizontal_3),
    ('turn', '翻页', CupertinoIcons.arrow_left_right),
    ('listening', '听书', CupertinoIcons.headphones),
    ('bookmarks', '书签', CupertinoIcons.bookmark),
  ];

  String get _rootTitle =>
      widget.scope == ReaderToolsScope.appearance ? '外观' : '阅读设置';

  List<(String, String, IconData)> get _visibleCategories =>
      widget.scope == ReaderToolsScope.appearance
      ? _categories
            .where(
              (item) =>
                  const {'body', 'title', 'page', 'theme'}.contains(item.$1),
            )
            .toList()
      : _categories;

  String _categoryTitle(String id) =>
      _categories.where((item) => item.$1 == id).firstOrNull?.$2 ?? '阅读设置';

  void _returnCategories() {
    _expand.stop();
    setState(() {
      _category = null;
      _activeAdjustment = null;
    });
    widget.onPreviewChanged?.call(false);
  }

  void _openCategory(String id, BuildContext tileContext) {
    final tile = tileContext.findRenderObject();
    _categoryOrigin = tile is RenderBox
        ? tile.localToGlobal(Offset.zero) & tile.size
        : null;
    setState(() => _category = id);
    if (widget.state.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _expand.value = 1;
    } else {
      _expand.forward(from: 0);
    }
  }

  Widget _categoryGrid(BuildContext context, {required bool compact}) {
    final p = _readerPreferences;
    final categories = _visibleCategories;
    final summaries = <String, String>{
      'body': '${_fontSize.round()} pt · ${_lineHeight.toStringAsFixed(2)} 倍行距',
      'title': p.showTitle
          ? '${p.titleScale.toStringAsFixed(1)} 倍 · ${p.titlePosition.label}'
          : '隐藏章节标题',
      'page': '页边距 · 状态栏 · 阅读信息',
      'theme': _look.label,
      'replace': '替换净化 · 阅读页显示',
      'turn': p.mode.label,
      'screen': p.hideSystemStatus ? '隐藏状态栏' : '显示状态栏',
      'listening': widget.listeningBuilder == null ? '当前不可用' : '语音 · 播放设置',
      'bookmarks': '${widget.state.bookmarksFor(widget.novel.id).length} 个已保存',
    };
    return _settingsItems(
      [
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
            // The real sheet has safe-area/margin insets beyond the viewport.
            // Keep a two-character heading on one line instead of shrinking it.
            final minimumCardWidth =
                MediaQuery.textScalerOf(context).scale(16) * 2 + 56;
            var columns = constraints.maxWidth >= 620 ? 4 : 2;
            while (columns > 1 &&
                (constraints.maxWidth - (columns - 1) * 10) / columns <
                    minimumCardWidth) {
              columns = columns == 4 ? 2 : 1;
            }
            return GridView.builder(
              key: const ValueKey('reader-settings-category-grid'),
              // The sheet/list already owns its insets. Inheriting the reader's
              // system padding here leaves a second status-bar-sized gap.
              padding: EdgeInsets.zero,
              primary: false,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: categories.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: 104 + math.max(0, textScale - 1) * 64,
              ),
              itemBuilder: (context, index) {
                final item = categories[index];
                final enabled =
                    item.$1 != 'listening' || widget.listeningBuilder != null;
                return Builder(
                  builder: (tileContext) => JellyTapSurface(
                    key: ValueKey('reader-settings-category-${item.$1}'),
                    onTap: enabled
                        ? () => _openCategory(item.$1, tileContext)
                        : null,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest
                            .withValues(alpha: enabled ? .42 : .22),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ArchiveIcon(item.$3, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: AppText(
                                    item.$2,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            AppText(
                              summaries[item.$1]!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
      compact: compact,
      shrinkWrap: true,
    );
  }

  Widget _animatedBody(Widget child) {
    if (_category == null ||
        widget.state.reduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return AnimatedBuilder(
      animation: _expand,
      child: child,
      builder: (context, child) {
        final progress = Curves.easeOutCubic.transform(_expand.value);
        return ClipPath(
          key: const ValueKey('reader-settings-category-reveal'),
          clipper: _CategoryRevealClipper(_categoryOrigin, _bodyKey, progress),
          child: Opacity(opacity: .35 + progress * .65, child: child),
        );
      },
    );
  }

  Widget _settingsItems(
    List<Widget> children, {
    required bool compact,
    bool shrinkWrap = false,
  }) {
    const padding = EdgeInsets.fromLTRB(24, 4, 24, 24);
    if (compact) {
      return Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }
    // Only visible controls take part in layout/paint. A single scroll-view
    // Column also laid out every offscreen slider and glass choice on entry.
    return ListView(
      key: const ValueKey('reader-settings-scroll'),
      primary: false,
      shrinkWrap: shrinkWrap,
      padding: padding,
      children: children,
    );
  }

  Widget _layout(
    BuildContext context, {
    required bool compact,
    required String category,
  }) => _settingsItems([
    if (category == 'page')
      const ArchiveSection(title: '布局', code: 'READER / LAYOUT'),
    if (category == 'page')
      _adjustment(
        GlassChoiceGroup<String>(
          enabled: !_changingScope,
          name: 'reader-style-scope',
          label: '排版范围',
          value: widget.state.independentReaderStyle(widget.novel.id)
              ? 'book'
              : 'shared',
          options: const {'shared': '通用', 'book': '本书'},
          optionName: (value) => value,
          labelSize: 14,
          optionSize: 12,
          onChanged: (value) => _changeStyleScope(value == 'book'),
        ),
      ),
    if (category == 'page')
      const ArchiveSection(title: '页眉页脚', code: 'READER / HEADER'),
    if (category == 'page')
      _adjustment(
        GlassTextButton(
          key: const ValueKey('reader-header-footer-entry'),
          onPressed: () => showJellySheet<void>(
            context: context,
            reduceMotion: widget.state.reduceMotion,
            heightFactor: .9,
            maxWidth: 720,
            builder: (_) => ReaderHeaderFooterConfig(
              preferences: _readerPreferences,
              onChanged: _preferences,
            ),
          ),
          child: Row(
            children: [
              const ArchiveIcon(CupertinoIcons.square_split_2x1, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppText(
                      '页边距',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AppText(
                      _headerFooterSummary(_readerPreferences),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AppText(
                '配置',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 2),
              const ArchiveIcon(CupertinoIcons.chevron_forward, size: 14),
            ],
          ),
        ),
      ),
    if (category == 'page')
      const ArchiveSection(title: '图片', code: 'READER / IMAGE'),
    if (category == 'page')
      _adjustment(
        ReaderChoicePicker<ReaderImageTap>(
          name: 'reader-image-tap',
          label: '点按图片',
          value: _readerPreferences.imageTap,
          options: {for (final tap in ReaderImageTap.values) tap: tap.label},
          onChanged: (tap) =>
              _preferences(_readerPreferences.copyWith(imageTap: tap)),
        ),
      ),
    if (category == 'turn' || category == 'theme')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (category == 'turn')
              ReaderChoicePicker<ReaderMode>(
                name: 'reader-mode',
                label: '阅读方式',
                value: _readerPreferences.mode,
                options: {
                  for (final mode in ReaderMode.values) mode: mode.label,
                },
                onChanged: (mode) =>
                    _preferences(_readerPreferences.copyWith(mode: mode)),
              ),
            if (category == 'turn')
              AnimatedOptionSection(
                expanded: _readerPreferences.mode == ReaderMode.vertical,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AppText(
                      '文字由上往下，列由右往左；向右滑动翻到下一页。',
                      style: TextStyle(fontSize: 12, height: 1.6),
                    ),
                    ReaderChoicePicker<ReaderVerticalLatinOrientation>(
                      name: 'reader-vertical-latin-orientation',
                      label: '英数方向',
                      value: _readerPreferences.verticalLatinOrientation,
                      options: {
                        for (final direction
                            in ReaderVerticalLatinOrientation.values)
                          direction: direction.label,
                      },
                      onChanged: (direction) => _preferences(
                        _readerPreferences.copyWith(
                          verticalLatinOrientation: direction,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (category == 'turn')
              AnimatedOptionSection(
                expanded: _readerPreferences.mode.paginated,
                child: ReaderChoicePicker<ReaderPageEffect>(
                  name: 'reader-page-effect',
                  label: '翻页效果',
                  value: _readerPreferences.pageEffect,
                  options: {
                    for (final effect in ReaderPageEffect.values)
                      effect: effect.label,
                  },
                  onChanged: (effect) => _preferences(
                    _readerPreferences.copyWith(pageEffect: effect),
                  ),
                ),
              ),
            if (category == 'turn')
              AnimatedOptionSection(
                expanded:
                    _readerPreferences.mode.paginated &&
                    _readerPreferences.pageEffect != ReaderPageEffect.none,
                child: ReaderChoicePicker<ReaderPageSpeed>(
                  name: 'reader-page-speed',
                  label: '翻页速度',
                  value: _readerPreferences.pageSpeed,
                  options: {
                    for (final speed in ReaderPageSpeed.values)
                      speed: speed.label,
                  },
                  onChanged: (speed) => _preferences(
                    _readerPreferences.copyWith(pageSpeed: speed),
                  ),
                ),
              ),
            if (category == 'theme')
              ReaderThemeShelf(
                preferences: _readerPreferences,
                appDark: _appDark,
                store: widget.state.backgrounds,
                onChanged: _preferences,
                onAdd: _openLegadoThemes,
                reduceMotion: widget.state.reduceMotion,
              ),
          ],
        ),
      ),
    if (category == 'replace')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _switch(
              context,
              '本书使用替换净化',
              _replaceRulesEnabled,
              _setReplaceRules,
            ),
            const SizedBox(height: 6),
            AppText(
              '替换规则只改变阅读页显示，不改写缓存正文。新建时预填当前书名，清空作用范围后可用于所有书籍。',
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                GlassTextButton(
                  onPressed: () => showReaderReplaceEditor(
                    context,
                    bookTitle: widget.novel.title,
                    reduceMotion: widget.state.reduceMotion,
                    active: _replaceRulesEnabled,
                  ),
                  child: const AppText('新建自定义替换'),
                ),
                GlassTextButton(
                  onPressed: () => pushNovelPage<void>(
                    context,
                    ReplaceRulesPage(
                      store: ReplaceRuleStore.shared,
                      reduceMotion: widget.state.reduceMotion,
                    ),
                    reduceMotion: widget.state.reduceMotion,
                  ),
                  child: const AppText('管理替换规则'),
                ),
              ],
            ),
            if (_replaceRulesOverridden)
              Align(
                alignment: Alignment.centerRight,
                child: GlassTextButton(
                  compact: true,
                  onPressed: _followGlobalReplaceRules,
                  child: const AppText('跟随全局设置'),
                ),
              ),
          ],
        ),
      ),
    if (category == 'replace' && _replaceRulesEnabled)
      _adjustment(
        EffectiveReplacesInline(
          pausedIds: widget.pausedReplaceIds,
          bookTitle: widget.novel.title,
          origin: ReplaceRuleStore.originFor(widget.novel),
          active: _replaceRulesEnabled,
        ),
      ),
    if (category == 'body')
      const ArchiveSection(title: '字体与语言', code: 'READER / FONT'),
    if (category == 'body' && widget.languages.length > 1)
      _adjustment(_languageOptions()),
    if (category == 'body')
      _adjustment(
        GlassTextButton(
          key: const ValueKey('reader-font-choice'),
          onPressed: () => pushNovelPage<void>(
            context,
            FontSettingsPage(
              state: widget.state,
              readerOnly: true,
              bookId: widget.novel.id,
              onReaderTypefaceChanged: widget.onReaderTypefaceChanged,
              onReaderPreferencesChanged: (value) => _preferences(value),
            ),
            reduceMotion: widget.state.reduceMotion,
          ),
          child: Row(
            children: [
              const ArchiveIcon(CupertinoIcons.textformat, size: 20),
              const SizedBox(width: 12),
              const Expanded(
                child: AppText(
                  '阅读字体',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              const ArchiveIcon(CupertinoIcons.chevron_forward, size: 14),
            ],
          ),
        ),
      ),
    if (category == 'theme')
      AnimatedOptionSection(
        expanded:
            _look.theme == null &&
            _look.paper.ink == null &&
            _readerPreferences.darkPaper(_appDark),
        child: _adjustment(
          ReaderValueSlider(
            sliderKey: const ValueKey('reader-night-text-brightness'),
            label: '夜读文字亮度',
            stepper: true,
            value: _readerPreferences.nightTextBrightness,
            min: .35,
            max: 1,
            format: (v) => '${(v * 100).round()}%',
            onPreview: (v) => _preferences(
              _readerPreferences.copyWith(nightTextBrightness: v),
              persist: false,
            ),
            onCommitted: (v) => _preferences(
              _readerPreferences.copyWith(nightTextBrightness: v),
            ),
            onInteractionChanged: (v) =>
                _preview(const ValueKey('reader-night-text-brightness'), v),
          ),
          const ValueKey('reader-night-text-brightness'),
        ),
      ),
    if (category == 'body')
      _adjustment(
        LanguageSettingMenu(
          key: const ValueKey('reader-language'),
          state: widget.state,
        ),
      ),
    if (category == 'body')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-font-slider'),
          label: '字体大小',
          stepper: true,
          value: _fontSize,
          min: minimumReaderFontSize,
          max: maximumReaderFontSize,
          divisions: (maximumReaderFontSize - minimumReaderFontSize).round(),
          format: (value) => '${value.round()} pt',
          onCommitted: widget.onFontSize,
          onPreview: widget.onFontPreview,
          onInteractionChanged: (value) =>
              _preview(const ValueKey('reader-font-slider'), value),
        ),
        const ValueKey('reader-font-slider'),
      ),
    if (category == 'body')
      const ArchiveSection(title: '段落与对齐', code: 'READER / PARAGRAPH'),
    if (category == 'body')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-line-height-slider'),
          label: _readerPreferences.mode == ReaderMode.vertical ? '列距' : '行距',
          stepper: true,
          value: _lineHeight,
          min: 1.3,
          max: 2.2,
          format: (value) => '${value.toStringAsFixed(2)} 倍',
          onCommitted: widget.onLineHeight,
          onPreview: widget.onLineHeightPreview,
          onInteractionChanged: (value) =>
              _preview(const ValueKey('reader-line-height-slider'), value),
        ),
        const ValueKey('reader-line-height-slider'),
      ),
    if (category == 'body')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ReaderValueSlider(
              sliderKey: const ValueKey('reader-paragraph-gap-slider'),
              label: '段落间距',
              stepper: true,
              value: _readerPreferences.paragraphGap,
              min: 0,
              max: 32,
              divisions: 16,
              format: (v) => _readerPreferences.paragraphGapOverride
                  ? '${v.round()} px'
                  : '原书',
              onPreview: (v) => _preferences(
                _readerPreferences.copyWith(
                  paragraphGap: v,
                  paragraphGapOverride: true,
                ),
                persist: false,
              ),
              onInteractionChanged: (v) =>
                  _preview(const ValueKey('reader-paragraph-gap-slider'), v),
              onCommitted: (v) => _preferences(
                _readerPreferences.copyWith(
                  paragraphGap: v,
                  paragraphGapOverride: true,
                ),
              ),
            ),
            Visibility(
              visible: _activeAdjustment == null,
              maintainSize: true,
              maintainState: true,
              maintainAnimation: true,
              child: Align(
                alignment: Alignment.centerRight,
                child: GlassTextButton(
                  key: const ValueKey('reader-paragraph-gap-original'),
                  compact: true,
                  onPressed: _readerPreferences.paragraphGapOverride
                      ? () => _preferences(
                          _readerPreferences.copyWith(
                            paragraphGap: 12,
                            paragraphGapOverride: false,
                          ),
                        )
                      : null,
                  child: const AppText('恢复原书段距'),
                ),
              ),
            ),
          ],
        ),
        const ValueKey('reader-paragraph-gap-slider'),
      ),
    if (category == 'body')
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _adjustment(
            ReaderChoicePicker<ReaderTextWeight>(
              name: 'reader-text-weight',
              label: '字重',
              value: _readerPreferences.textWeight,
              options: {
                for (final weight in ReaderTextWeight.values)
                  weight: weight.label,
              },
              onChanged: (weight) =>
                  _preferences(_readerPreferences.copyWith(textWeight: weight)),
            ),
          ),
          _adjustment(
            ReaderChoicePicker<ReaderChineseConversion>(
              name: 'reader-chinese-conversion',
              label: '简繁显示',
              value: _readerPreferences.chineseConversion,
              options: {
                for (final mode in ReaderChineseConversion.values)
                  mode: mode.shortLabel,
              },
              onChanged: (mode) => _preferences(
                _readerPreferences.copyWith(chineseConversion: mode),
              ),
            ),
          ),
          _adjustment(
            ReaderValueSlider(
              sliderKey: const ValueKey('reader-letter-spacing'),
              label: '字间距',
              stepper: true,
              value: _readerPreferences.letterSpacing,
              min: -.5,
              max: 3,
              divisions: 35,
              format: (v) => '${v.toStringAsFixed(1)} px',
              onPreview: (v) => _preferences(
                _readerPreferences.copyWith(letterSpacing: v),
                persist: false,
              ),
              onCommitted: (v) =>
                  _preferences(_readerPreferences.copyWith(letterSpacing: v)),
              onInteractionChanged: (v) =>
                  _preview(const ValueKey('reader-letter-spacing'), v),
            ),
            const ValueKey('reader-letter-spacing'),
          ),
        ],
      ),
    if (category == 'body')
      const ArchiveSection(title: '文字效果', code: 'READER / TEXT EFFECTS'),
    if (category == 'body')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _switch(
              context,
              '正文阴影',
              _readerPreferences.textShadow,
              (v) => _preferences(_readerPreferences.copyWith(textShadow: v)),
            ),
            _switch(
              context,
              '标点挤压',
              _readerPreferences.compressPunctuation,
              (v) => _preferences(
                _readerPreferences.copyWith(compressPunctuation: v),
              ),
            ),
            if (_readerPreferences.textShadow) ...[
              ReaderValueSlider(
                sliderKey: const ValueKey('reader-shadow-radius'),
                label: '阴影半径',
                stepper: true,
                value: _readerPreferences.shadowRadius,
                min: 0,
                max: 12,
                divisions: 12,
                format: (v) => '${v.round()} px',
                onCommitted: (v) =>
                    _preferences(_readerPreferences.copyWith(shadowRadius: v)),
              ),
              ReaderValueSlider(
                sliderKey: const ValueKey('reader-shadow-opacity'),
                label: '阴影浓度',
                stepper: true,
                value: _readerPreferences.shadowOpacity,
                min: 0,
                max: 1,
                divisions: 10,
                format: (v) => '${(v * 100).round()}%',
                onCommitted: (v) =>
                    _preferences(_readerPreferences.copyWith(shadowOpacity: v)),
              ),
            ],
          ],
        ),
        const ValueKey('reader-shadow-radius'),
      ),
    if (category == 'body')
      _adjustment(
        ReaderChoicePicker<ReaderTextUnderline>(
          name: 'reader-text-underline',
          label: '下划线',
          value: _readerPreferences.underline,
          options: {
            for (final style in ReaderTextUnderline.values) style: style.label,
          },
          onChanged: (style) =>
              _preferences(_readerPreferences.copyWith(underline: style)),
        ),
      ),
    if (category == 'body' &&
        _readerPreferences.underline != ReaderTextUnderline.none)
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-underline-thickness'),
          label: '下划线粗细',
          stepper: true,
          value: _readerPreferences.underlineThickness,
          min: .5,
          max: 3,
          divisions: 10,
          format: (v) => '${v.toStringAsFixed(1)} px',
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(underlineThickness: v)),
        ),
        const ValueKey('reader-underline-thickness'),
      ),
    if (category == 'body')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-indent-count'),
          label: '首行缩进',
          stepper: true,
          value: _readerPreferences.indentCount.toDouble(),
          min: 0,
          max: 4,
          divisions: 4,
          format: (v) => v == 0 ? '不缩进' : '${v.round()} 字',
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(indentCount: v.round())),
        ),
        const ValueKey('reader-indent-count'),
      ),
    if (category == 'body')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _switch(
              context,
              '正文斜体',
              _readerPreferences.italic,
              (v) => _preferences(_readerPreferences.copyWith(italic: v)),
            ),
            _switch(
              context,
              _readerPreferences.mode == ReaderMode.vertical ? '上下对齐' : '两端对齐',
              _readerPreferences.justify,
              (v) => _preferences(_readerPreferences.copyWith(justify: v)),
            ),
            if (_readerPreferences.mode == ReaderMode.paged)
              _switch(
                context,
                '避免跨页孤行',
                _readerPreferences.avoidWidowsOrphans,
                (v) => _preferences(
                  _readerPreferences.copyWith(avoidWidowsOrphans: v),
                ),
              ),
            _switch(
              context,
              '使用出版方字体',
              widget.state.readerTypefaceFor(widget.novel.id) ==
                  publisherFontId(widget.novel.id),
              (v) {
                final action = widget.onUsePublisherFont?.call(v);
                action?.whenComplete(() {
                  if (mounted) setState(() {});
                });
              },
            ),
          ],
        ),
      ),
    if (category == 'page')
      const ArchiveSection(title: '预下载', code: 'READER / PREDOWNLOAD'),
    if (category == 'page')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-predownload-ahead'),
          label: '向后预下载',
          stepper: true,
          value: _readerPreferences.preDownloadAhead.toDouble(),
          min: 0,
          max: 20,
          divisions: 20,
          format: (v) => v == 0 ? '关闭' : '${v.round()} 章',
          onCommitted: (v) => _preferences(
            _readerPreferences.copyWith(preDownloadAhead: v.round()),
          ),
        ),
        const ValueKey('reader-predownload-ahead'),
      ),
    if (category == 'page')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-predownload-behind'),
          label: '向前预下载',
          stepper: true,
          value: _readerPreferences.preDownloadBehind.toDouble(),
          min: 0,
          max: 10,
          divisions: 10,
          format: (v) => v == 0 ? '关闭' : '${v.round()} 章',
          onCommitted: (v) => _preferences(
            _readerPreferences.copyWith(preDownloadBehind: v.round()),
          ),
        ),
        const ValueKey('reader-predownload-behind'),
      ),
    if (category == 'body')
      const ArchiveSection(title: '插图', code: 'READER / IMAGES'),
    if (category == 'body')
      _adjustment(
        ReaderChoicePicker<ReaderImageNightMode>(
          name: 'reader-image-night-mode',
          label: '夜间插图',
          value: _readerPreferences.imageNightMode,
          options: {
            for (final mode in ReaderImageNightMode.values) mode: mode.label,
          },
          onChanged: (mode) =>
              _preferences(_readerPreferences.copyWith(imageNightMode: mode)),
        ),
      ),
    if (category == 'body' &&
        _readerPreferences.imageNightMode == ReaderImageNightMode.dim)
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-image-night-dim'),
          label: '压暗程度',
          stepper: true,
          value: _readerPreferences.imageNightDim,
          min: 0,
          max: 1,
          divisions: 10,
          format: (v) => '${(v * 100).round()}%',
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(imageNightDim: v)),
        ),
        const ValueKey('reader-image-night-dim'),
      ),
    if (category == 'body')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-image-max-height'),
          label: '插图最大高度',
          stepper: true,
          value: _readerPreferences.imageMaxHeightRatio,
          min: .3,
          max: 1,
          divisions: 14,
          format: (v) => v >= .999 ? '不限' : '${(v * 100).round()}% 屏高',
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(imageMaxHeightRatio: v)),
        ),
        const ValueKey('reader-image-max-height'),
      ),
    if (category == 'title')
      const ArchiveSection(title: '章节标题', code: 'READER / TITLE'),
    if (category == 'title')
      _adjustment(
        ReaderChoicePicker<ReaderTitlePosition>(
          name: 'reader-title-position',
          label: '标题位置',
          value: _readerPreferences.titlePosition,
          options: {
            for (final position in ReaderTitlePosition.values)
              position: position.label,
          },
          onChanged: (position) => _preferences(
            _readerPreferences.copyWith(titlePosition: position),
          ),
        ),
      ),
    if (category == 'title')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _switch(
              context,
              '字号跟随正文',
              _readerPreferences.titleSizeRelative,
              (v) => _preferences(
                _readerPreferences.copyWith(titleSizeRelative: v),
              ),
            ),
            _switch(
              context,
              '标题分隔线',
              _readerPreferences.titleDivider,
              (v) => _preferences(_readerPreferences.copyWith(titleDivider: v)),
            ),
          ],
        ),
      ),
    if (category == 'title' && !_readerPreferences.titleSizeRelative)
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-title-size'),
          label: '固定标题字号',
          stepper: true,
          value: _readerPreferences.titleSize,
          min: 10,
          max: 40,
          divisions: 30,
          format: (v) => '${v.round()} pt',
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(titleSize: v)),
        ),
        const ValueKey('reader-title-size'),
      ),
    if (category == 'title' && _readerPreferences.titleSizeRelative)
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-title-scale'),
          label: '标题字号',
          stepper: true,
          value: _readerPreferences.titleScale,
          min: .6,
          max: 2.5,
          divisions: 19,
          format: (v) => '${v.toStringAsFixed(1)} 倍',
          onPreview: (v) => _preferences(
            _readerPreferences.copyWith(titleScale: v),
            persist: false,
          ),
          onInteractionChanged: (v) =>
              _preview(const ValueKey('reader-title-scale'), v),
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(titleScale: v)),
        ),
        const ValueKey('reader-title-scale'),
      ),
    if (category == 'title')
      _adjustment(
        ReaderChoicePicker<ReaderTextWeight>(
          name: 'reader-title-weight',
          label: '标题字重',
          value: _readerPreferences.titleWeight,
          options: {
            for (final weight in ReaderTextWeight.values) weight: weight.label,
          },
          onChanged: (weight) =>
              _preferences(_readerPreferences.copyWith(titleWeight: weight)),
        ),
      ),
    if (category == 'title')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-title-top-spacing'),
          label: '标题上方留白',
          stepper: true,
          value: _readerPreferences.titleTopSpacing,
          min: 0,
          max: 200,
          divisions: 200,
          format: (v) => '${v.round()} px',
          onPreview: (v) => _preferences(
            _readerPreferences.copyWith(titleTopSpacing: v),
            persist: false,
          ),
          onInteractionChanged: (v) =>
              _preview(const ValueKey('reader-title-top-spacing'), v),
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(titleTopSpacing: v)),
        ),
        const ValueKey('reader-title-top-spacing'),
      ),
    if (category == 'title')
      _adjustment(
        ReaderValueSlider(
          sliderKey: const ValueKey('reader-title-bottom-spacing'),
          label: '标题下方留白',
          stepper: true,
          value: _readerPreferences.titleBottomSpacing,
          min: 0,
          max: 200,
          divisions: 200,
          format: (v) => '${v.round()} px',
          onPreview: (v) => _preferences(
            _readerPreferences.copyWith(titleBottomSpacing: v),
            persist: false,
          ),
          onInteractionChanged: (v) =>
              _preview(const ValueKey('reader-title-bottom-spacing'), v),
          onCommitted: (v) =>
              _preferences(_readerPreferences.copyWith(titleBottomSpacing: v)),
        ),
        const ValueKey('reader-title-bottom-spacing'),
      ),
    if (category == 'title')
      _adjustment(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _switch(
              context,
              '翻页正文显示章节标题',
              _readerPreferences.pagedChapterHeading,
              (v) => _preferences(
                _readerPreferences.copyWith(pagedChapterHeading: v),
              ),
            ),
          ],
        ),
      ),
    if (category == 'title')
      _adjustment(
        AppText(
          '开启后，翻页模式会在正文顶部绘制「章号 + 章名」两行标题（对标 RM/多看）；滚动模式本来就在章节开头显示标题。',
          style: TextStyle(
            fontSize: 12,
            height: 1.6,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    if (category == 'turn') ..._behaviorItems(context, 'turn'),
    if (category == 'page')
      const ArchiveSection(title: '阅读信息', code: 'READER / STATUS'),
    if (category == 'page') ..._behaviorItems(context, 'screen'),
    if (category == 'body' || category == 'title' || category == 'page')
      _adjustment(
        Align(
          alignment: Alignment.centerRight,
          child: GlassTextButton(
            onPressed: widget.onReset,
            child: const AppText('恢复默认排版'),
          ),
        ),
      ),
  ], compact: compact);

  Widget _bookmarks(BuildContext context) => AnimatedBuilder(
    animation: widget.state.bookmarkChanges,
    builder: (context, _) {
      final marks = widget.state.bookmarksFor(widget.novel.id);
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      // Fit a few compact previews without intrinsically laying out a long list.
      final previewHeight =
          36 +
          marks
              .take(4)
              .fold<double>(
                0,
                (height, mark) =>
                    height +
                    66 +
                    (mark.quote.isEmpty ? 0 : 62 * scale) +
                    (mark.note.isEmpty ? 0 : 28 * scale),
              );
      return SizedBox(
        height: marks.isEmpty
            ? 132
            : math.min(
                math.min(480, MediaQuery.sizeOf(context).height * .56),
                previewHeight,
              ),
        child: CustomScrollView(
          key: const ValueKey('reader-bookmarks-scroll'),
          primary: false,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppText(
                      '本书 ${marks.length} 条记录',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_storageError != null)
                      AppText(
                        _storageError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (marks.isEmpty)
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(24, 20, 24, 28),
                sliver: SliverToBoxAdapter(
                  child: AppText('点右上角＋保存当前位置，或长按正文添加标记与批注。'),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                sliver: SliverList.builder(
                  itemCount: marks.length,
                  itemBuilder: (context, index) {
                    final mark = marks[index];
                    final chapter = widget.state.chapterForPosition(
                      widget.novel,
                      mark.position,
                    );
                    return JellyTapSurface(
                      key: ValueKey('reader-bookmark-${mark.id}'),
                      onTap: chapter == null
                          ? null
                          : () {
                              Navigator.pop(context, ReaderOpenBookmark(mark));
                            },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              key: ValueKey(
                                'reader-bookmark-heading-${mark.id}',
                              ),
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      AppText(
                                        mark.chapterTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      AppText(
                                        chapter == null
                                            ? '章节已从目录移除'
                                            : '第 ${chapter + 1} 章 · ${(mark.position.fraction * 100).round()}%',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                GlassIconButton(
                                  key: ValueKey(
                                    'reader-bookmark-category-${mark.id}',
                                  ),
                                  icon: CupertinoIcons.folder,
                                  label: '分类书签 ${mark.id}',
                                  liveGlass: false,
                                  transparent: true,
                                  onPressed: () => organizeBookmark(
                                    context,
                                    widget.state,
                                    widget.novel.id,
                                    mark,
                                  ),
                                ),
                                GlassIconButton(
                                  key: ValueKey(
                                    'reader-bookmark-edit-${mark.id}',
                                  ),
                                  icon: CupertinoIcons.pencil,
                                  label: '查看与编辑书签 ${mark.id}',
                                  liveGlass: false,
                                  transparent: true,
                                  onPressed: () => _editBookmark(mark),
                                ),
                              ],
                            ),
                            ReaderBookmarkExcerpt(
                              mark: mark,
                              quoteMaxLines: 2,
                              noteMaxLines: 1,
                              compact: true,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _switch(
    BuildContext context,
    String title,
    bool value,
    ValueChanged<bool> changed,
  ) => Row(
    children: [
      Expanded(child: AppText(title)),
      AppControls.toggle(context, value: value, onChanged: changed),
    ],
  );

  List<Widget> _behaviorItems(BuildContext context, String category) {
    final prefs = _readerPreferences;
    return [
      if (category == 'turn' &&
          isLocalBook(widget.novel.id) &&
          widget.listeningBuilder != null)
        GlassTextButton(
          key: const ValueKey('reader-local-listening'),
          onPressed: () => Navigator.pop(context, const ReaderOpenListening()),
          child: const Row(
            children: [
              ArchiveIcon(CupertinoIcons.headphones, size: 20),
              SizedBox(width: 12),
              AppText('听书'),
            ],
          ),
        ),
      if (category == 'turn' && widget.canHandoff)
        GlassTextButton(
          key: const ValueKey('reader-handoff-entry'),
          onPressed: () => Navigator.pop(context, const ReaderOpenHandoff()),
          child: const Row(
            children: [
              ArchiveIcon(CupertinoIcons.device_laptop, size: 20),
              SizedBox(width: 12),
              Expanded(child: AppText('在其他设备续读')),
            ],
          ),
        ),
      if (category == 'screen')
        _adjustment(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _switch(
                context,
                '隐藏系统状态栏',
                prefs.hideSystemStatus,
                (v) => _preferences(prefs.copyWith(hideSystemStatus: v)),
              ),
              const AppText(
                '章节名始终显示在底部。隐藏系统状态栏后，可单独选择是否显示阅读时间和电量。',
                style: TextStyle(fontSize: 12, height: 1.6),
              ),
              FutureBuilder<bool>(
                future: _floatingNavigation,
                builder: (context, value) => value.data != true
                    ? const SizedBox.shrink()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 8),
                          const AppText(
                            '系统悬浮球需在「系统和更新 → 系统导航方式 → 悬浮导航」中关闭。',
                            style: TextStyle(fontSize: 12, height: 1.6),
                          ),
                          GlassTextButton(
                            onPressed: () async {
                              try {
                                await _systemControls.invokeMethod<void>(
                                  'navigationSettings',
                                );
                              } catch (_) {
                                if (context.mounted) {
                                  showNovelFeedback(context, '请在手机设置中搜索「悬浮导航」');
                                }
                              }
                            },
                            child: const AppText('打开系统设置'),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      if (category == 'screen')
        AnimatedOptionSection(
          expanded: prefs.hideSystemStatus,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _adjustment(
                Padding(
                  key: const ValueKey('reader-status-visibility'),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: _switch(
                    context,
                    '显示时间与电量',
                    prefs.showStatusInfo,
                    (v) => _preferences(prefs.copyWith(showStatusInfo: v)),
                  ),
                ),
              ),
              AnimatedOptionSection(
                expanded: prefs.showStatusInfo,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _adjustment(
                      ReaderValueSlider(
                        sliderKey: const ValueKey('reader-status-font-size'),
                        label: '阅读信息字号',
                        stepper: true,
                        value: prefs.statusFontSize,
                        min: 9,
                        max: 18,
                        divisions: 9,
                        format: (v) => '${v.round()} pt',
                        onPreview: (v) => _preferences(
                          prefs.copyWith(statusFontSize: v),
                          persist: false,
                        ),
                        onCommitted: (v) =>
                            _preferences(prefs.copyWith(statusFontSize: v)),
                        onInteractionChanged: (v) => _preview(
                          const ValueKey('reader-status-font-size'),
                          v,
                        ),
                      ),
                      const ValueKey('reader-status-font-size'),
                    ),
                    _adjustment(
                      ReaderValueSlider(
                        sliderKey: const ValueKey('reader-status-top-offset'),
                        label: '阅读信息上下位置',
                        stepper: true,
                        value: prefs.statusTopOffset,
                        min: -8,
                        max: 24,
                        divisions: 32,
                        format: (v) => v == 0
                            ? '居中'
                            : '${v > 0 ? '下移' : '上移'} ${v.abs().round()} px',
                        onPreview: (v) => _preferences(
                          prefs.copyWith(statusTopOffset: v),
                          persist: false,
                        ),
                        onCommitted: (v) =>
                            _preferences(prefs.copyWith(statusTopOffset: v)),
                        onInteractionChanged: (v) => _preview(
                          const ValueKey('reader-status-top-offset'),
                          v,
                        ),
                      ),
                      const ValueKey('reader-status-top-offset'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (category == 'screen')
        AnimatedOptionSection(
          expanded: prefs.showReaderStatus,
          child: _adjustment(
            ReaderValueSlider(
              sliderKey: const ValueKey('reader-status-inset'),
              label: '阅读信息左右留边',
              stepper: true,
              value: prefs.statusSideInset,
              min: 0,
              max: 96,
              divisions: 48,
              format: (v) => v == 0 ? '自动' : '+${v.round()} px',
              onPreview: (v) => _preferences(
                prefs.copyWith(statusSideInset: v),
                persist: false,
              ),
              onCommitted: (v) =>
                  _preferences(prefs.copyWith(statusSideInset: v)),
              onInteractionChanged: (v) =>
                  _preview(const ValueKey('reader-status-inset'), v),
            ),
            const ValueKey('reader-status-inset'),
          ),
        ),
      ...[
        if (category == 'screen') ...[
          if (LocalPlatform.readerAppearance)
            AnimatedBuilder(
              animation: widget.state.readerBehaviorChanges,
              builder: (context, _) => Row(
                children: [
                  const Expanded(child: AppText('阅读时保持亮屏')),
                  AppControls.toggle(
                    context,
                    key: const ValueKey('reader-keep-screen-on'),
                    value: widget.state.keepScreenOn,
                    onChanged: (value) async {
                      try {
                        await widget.state.setKeepScreenOn(value);
                      } catch (_) {
                        if (context.mounted) {
                          showNovelFeedback(context, '亮屏设置保存失败，请重试');
                        }
                      }
                    },
                  ),
                ],
              ),
            ),
          GlassTextButton(
            onPressed: () => Navigator.pop(context, const ReaderEnterFocus()),
            child: const AppText('专注阅读 · 隐藏控件'),
          ),
          const Divider(height: 24),
        ],
        if (category == 'turn') ...[
          Row(
            children: [
              const Expanded(child: AppText('章节入场动画')),
              AppControls.toggle(
                context,
                key: const ValueKey('reader-chapter-entrance'),
                value: prefs.chapterEntrance,
                onChanged: (value) =>
                    _preferences(prefs.copyWith(chapterEntrance: value)),
              ),
            ],
          ),
          const AppText(
            '只控制打开章节时的额外入场；跨章仍沿用翻页效果。',
            style: TextStyle(fontSize: 12, height: 1.6),
          ),
          _switch(
            context,
            '分区点按翻页',
            prefs.tapPaging,
            (v) => _preferences(prefs.copyWith(tapPaging: v)),
          ),
          AppText(
            !prefs.tapPaging
                ? '点按中间显示控件，左右两侧不翻页。'
                : prefs.tapBothSidesNext
                ? '左右两侧前进，中间显示控件。'
                : '常规布局左侧上一页、中间显示控件、右侧下一页；竖排翻页方向相反。',
            style: const TextStyle(fontSize: 12, height: 1.6),
          ),
          AnimatedOptionSection(
            expanded: prefs.tapPaging,
            child: Row(
              children: [
                const Expanded(child: AppText('左右点按均为下一页')),
                AppControls.toggle(
                  context,
                  key: const ValueKey('reader-tap-both-sides-next'),
                  value: prefs.tapBothSidesNext,
                  onChanged: (value) =>
                      _preferences(prefs.copyWith(tapBothSidesNext: value)),
                ),
              ],
            ),
          ),
          AnimatedOptionSection(
            expanded: prefs.tapPaging && !prefs.tapBothSidesNext,
            child: Wrap(
              spacing: 8,
              children: [
                for (final layout in ReaderTapLayout.values)
                  Semantics(
                    selected: prefs.tapLayout == layout,
                    child: GlassTextButton(
                      key: ValueKey('reader-tap-layout-${layout.name}'),
                      compact: true,
                      selected: prefs.tapLayout == layout,
                      onPressed: () =>
                          _preferences(prefs.copyWith(tapLayout: layout)),
                      child: AppText(
                        layout.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          AnimatedOptionSection(
            expanded:
                prefs.tapPaging &&
                !prefs.tapBothSidesNext &&
                (prefs.tapLayout == ReaderTapLayout.leftHand ||
                    prefs.tapLayout == ReaderTapLayout.rightHand),
            child: AppText(
              '${prefs.tapLayout == ReaderTapLayout.rightHand ? '右' : '左'}半屏上部回退、下部前进，另一侧显示控件。',
              style: const TextStyle(fontSize: 12, height: 1.6),
            ),
          ),
          if (prefs.tapPaging &&
              !prefs.tapBothSidesNext &&
              prefs.tapLayout == ReaderTapLayout.custom)
            Column(
              children: [
                for (var row = 0; row < 3; row++)
                  Row(
                    children: [
                      for (var col = 0; col < 3; col++)
                        Expanded(
                          child: GlassTextButton(
                            compact: true,
                            onPressed: () => _editTapCell(row * 3 + col),
                            child: AppText(
                              prefs.tapGrid[row * 3 + col].label,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  ),
                const AppText(
                  '点选区域设置动作；至少保留一格显示控件。',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          if (LocalPlatform.android)
            for (final previous in [true, false])
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  GlassTextButton(
                    onPressed: () => _recordPageKey(previous),
                    child: AppText('录入${previous ? '上一页' : '下一页'}按键'),
                  ),
                  for (final code
                      in previous ? prefs.previousKeys : prefs.nextKeys)
                    GlassTextButton(
                      compact: true,
                      onPressed: () {
                        final current = _readerPreferences;
                        _preferences(
                          current.copyWith(
                            previousKeys: previous
                                ? ([...current.previousKeys]..remove(code))
                                : null,
                            nextKeys: previous
                                ? null
                                : ([...current.nextKeys]..remove(code)),
                          ),
                        );
                      },
                      child: AppText('移除键 $code'),
                    ),
                ],
              ),
          if (LocalPlatform.volumePaging)
            _switch(
              context,
              '音量键翻页',
              prefs.volumePaging,
              (v) => _preferences(prefs.copyWith(volumePaging: v)),
            ),
          const Divider(height: 24),
          ReaderValueSlider(
            sliderKey: const ValueKey('reader-auto-scroll-speed'),
            label: prefs.mode.paginated ? '自动翻页间隔' : '自动滚动速度',
            stepper: true,
            value: prefs.mode.paginated
                ? 600 / prefs.autoScrollSpeed
                : prefs.autoScrollSpeed,
            min: prefs.mode.paginated ? 7.5 : 8,
            max: prefs.mode.paginated ? 75 : 80,
            divisions: 36,
            format: (v) =>
                prefs.mode.paginated ? '${v.round()} 秒' : '${v.round()} px/s',
            onCommitted: (v) => _preferences(
              prefs.copyWith(
                autoScrollSpeed: prefs.mode.paginated ? 600 / v : v,
              ),
            ),
          ),
          GlassTextButton(
            key: const ValueKey('reader-auto-scroll-start'),
            onPressed: widget.position == null
                ? null
                : () => Navigator.pop(context, const ReaderStartAutoScroll()),
            child: AppText(prefs.mode.paginated ? '开始自动翻页' : '开始自动滚动'),
          ),
          const AppText(
            '点按正文、手动滑动或切到后台即可暂停。',
            style: TextStyle(fontSize: 12, height: 1.6),
          ),
          const Divider(height: 24),
        ],
        if (category == 'screen') ...[
          if (LocalPlatform.readerAppearance)
            _switch(
              context,
              '左边缘滑动调亮度',
              prefs.edgeBrightness,
              (v) => _preferences(prefs.copyWith(edgeBrightness: v)),
            ),
          if (LocalPlatform.readerAppearance)
            _switch(
              context,
              '亮度跟随系统',
              prefs.brightness == null,
              (v) => _preferences(
                prefs.copyWith(brightness: .7, systemBrightness: v),
              ),
            ),
        ],
      ].map((child) => _adjustment(child)),
      if (category == 'screen' && LocalPlatform.readerAppearance)
        AnimatedOptionSection(
          expanded: prefs.brightness != null,
          child: _adjustment(
            ReaderValueSlider(
              sliderKey: const ValueKey('reader-brightness'),
              label: '阅读亮度',
              stepper: true,
              value: prefs.brightness ?? .7,
              min: 0,
              max: 1,
              format: (v) => '${(v * 100).round()}%',
              onPreview: (v) => _preferences(
                _readerPreferences.copyWith(brightness: v),
                persist: false,
              ),
              onInteractionChanged: (v) =>
                  _preview(const ValueKey('reader-brightness'), v),
              onCommitted: (v) =>
                  _preferences(_readerPreferences.copyWith(brightness: v)),
            ),
            const ValueKey('reader-brightness'),
          ),
        ),
    ];
  }
}

/// Reveals the detail surface outward from the selected card, without laying
/// out the controls at intermediate sizes or adding another backdrop filter.
class _CategoryRevealClipper extends CustomClipper<Path> {
  const _CategoryRevealClipper(
    this.origin,
    this.coordinateSpace,
    this.progress,
  );
  final Rect? origin;
  final GlobalKey coordinateSpace;
  final double progress;

  @override
  Path getClip(Size size) {
    final bounds = Offset.zero & size;
    final body = coordinateSpace.currentContext?.findRenderObject();
    // Resolve during paint, after the sheet has its new height. This keeps the
    // very first frame at the tapped card even while the surface grows upward.
    final start = origin != null && body is RenderBox && body.hasSize
        ? body.globalToLocal(origin!.topLeft) & origin!.size
        : bounds;
    final rect = Rect.lerp(start, bounds, progress)!;
    return Path()..addRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(18 * (1 - progress))),
    );
  }

  @override
  bool shouldReclip(_CategoryRevealClipper old) =>
      origin != old.origin || progress != old.progress;
}

class ReaderChoicePicker<T extends Enum> extends StatelessWidget {
  const ReaderChoicePicker({
    super.key,
    required this.name,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.paperNight,
  });
  final String name, label;
  final T? value;
  final bool? paperNight;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => GlassChoiceGroup<T>(
    name: name,
    label: label,
    value: value,
    options: options,
    optionName: (option) => option.name,
    onChanged: onChanged,
    labelSize: 14,
    optionSize: 12,
    leading: T == ReaderPaper
        ? (option) {
            final paper = option as ReaderPaper;
            final dark =
                paperNight ?? (Theme.of(context).brightness == Brightness.dark);
            return Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: ReaderPreferences(paper: paper).background(dark),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            );
          }
        : null,
  );
}

class _AdjustmentPlate extends CustomPainter {
  const _AdjustmentPlate(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(12),
        const Radius.circular(16),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_AdjustmentPlate oldDelegate) =>
      color != oldDelegate.color;
}

class ReaderValueSlider extends StatefulWidget {
  const ReaderValueSlider({
    super.key,
    required this.sliderKey,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onCommitted,
    this.divisions,
    this.onPreview,
    this.onInteractionChanged,
    this.hapticSteps,
    this.inline = false,
    this.stepper = false,
    this.leading,
    this.reconcileValue = false,
    this.showLabels = true,
  });
  final Key sliderKey;
  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double) format;
  final ValueChanged<double>? onCommitted;
  final ValueChanged<double>? onPreview;
  final ValueChanged<bool>? onInteractionChanged;
  final int? hapticSteps;
  final bool inline;
  final bool stepper;
  final Widget? leading;
  final bool reconcileValue;
  final bool showLabels;

  @override
  State<ReaderValueSlider> createState() => _ReaderValueSliderState();
}

class _ReaderValueSliderState extends State<ReaderValueSlider> {
  late double _draft = widget.value;
  bool _dragging = false;
  bool _pointerCancelled = false;
  bool _previewChanged = false;
  double get _unit => (widget.max - widget.min) / (widget.divisions ?? 20);
  int _notch(double value) =>
      ((value - widget.min) /
              (widget.max - widget.min) *
              (widget.hapticSteps ?? widget.divisions ?? 20))
          .round();

  void _change(double value) {
    final next = value.clamp(widget.min, widget.max);
    final previous = _draft;
    final firstDragChange = _dragging && !_previewChanged;
    if (_dragging && next != _draft) _previewChanged = true;
    setState(() => _draft = next);
    // The reader owns both its explicit progress cadence and semantic steps;
    // the glass adapter is muted so one changed value cannot pulse twice.
    if (next != previous &&
        (firstDragChange || !_dragging || _notch(next) != _notch(previous))) {
      AppHaptics.play(
        context,
        next == widget.min || next == widget.max
            ? HapticCue.boundary
            : HapticCue.detent,
      );
    }
    // Accessibility increments have no pointer drag/end callback.
    if (_dragging) {
      widget.onPreview?.call(_draft);
    } else {
      widget.onCommitted?.call(_draft);
    }
  }

  void _adjust(double direction) {
    _change((_draft + direction * _unit).clamp(widget.min, widget.max));
  }

  void _finish() {
    if (!_dragging) return;
    _dragging = false;
    if (_previewChanged) widget.onCommitted?.call(_draft);
    widget.onInteractionChanged?.call(false);
  }

  @override
  void dispose() {
    if (_dragging && _previewChanged) {
      // Back navigation can remove the slider before the control's end callback.
      // Retain the last visible value without calling the disposed sheet.
      final commit = widget.onCommitted, draft = _draft;
      scheduleMicrotask(() => commit?.call(draft));
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(ReaderValueSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging &&
        (oldWidget.value != widget.value || widget.reconcileValue)) {
      _draft = widget.value;
    }
  }

  Widget _slider(BuildContext context) => SizedBox(
    height: widget.inline ? 48 : 52,
    child: Semantics(
      key: ValueKey('reader-slider-semantics-${widget.label}'),
      label: widget.label,
      value: widget.format(_draft),
      increasedValue: widget.format(
        (_draft + _unit).clamp(widget.min, widget.max),
      ),
      decreasedValue: widget.format(
        (_draft - _unit).clamp(widget.min, widget.max),
      ),
      slider: true,
      enabled: widget.onCommitted != null,
      onIncrease: widget.onCommitted == null || _draft >= widget.max
          ? null
          : () => _adjust(1),
      onDecrease: widget.onCommitted == null || _draft <= widget.min
          ? null
          : () => _adjust(-1),
      child: ExcludeSemantics(
        child: Listener(
          onPointerCancel: (_) {
            _pointerCancelled = _dragging;
            _finish();
          },
          child: AppControls.slider(
            context,
            key: widget.sliderKey,
            value: _draft.clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            haptics: false,
            compact: widget.inline,
            onChanged: widget.onCommitted == null ? null : _change,
            onChangeStart: (_) {
              _pointerCancelled = false;
              _dragging = true;
              _previewChanged = false;
              widget.onInteractionChanged?.call(true);
            },
            onChangeEnd: (value) {
              if (_pointerCancelled) return;
              if (_dragging) {
                _draft = value.clamp(widget.min, widget.max);
                _finish();
              } else {
                widget.onCommitted?.call(value);
              }
            },
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.showLabels) return _slider(context);
    if (widget.stepper) return _stepperLayout(context);
    final value = AppText(
      widget.format(_draft),
      maxLines: 1,
      style: TextStyle(
        fontSize: widget.inline ? 13 : 12,
        fontWeight: widget.inline ? FontWeight.w600 : null,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
    if (widget.inline) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final leading = widget.leading ?? AppText(widget.label);
          double textWidth(String text) {
            final painter = TextPainter(
              text: TextSpan(
                text: text,
                style: DefaultTextStyle.of(
                  context,
                ).style.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final width = painter.width;
            painter.dispose();
            return width;
          }

          final label = leading is AppText ? leading.data : widget.label;
          final valueWidth = textWidth('100%');
          final trailing = widget.reconcileValue
              ? SizedBox(
                  width: valueWidth,
                  child: Align(alignment: Alignment.centerRight, child: value),
                )
              : value;
          final required = textWidth(label) + valueWidth + 8 + 140;
          // Keep a useful track and readable labels. At larger type the same
          // capsule grows by a label row instead of compressing either target.
          if (constraints.maxWidth < required) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(child: leading),
                    trailing,
                  ],
                ),
                _slider(context),
              ],
            );
          }
          return Row(
            children: [
              leading,
              const SizedBox(width: 4),
              Expanded(child: _slider(context)),
              const SizedBox(width: 4),
              trailing,
            ],
          );
        },
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  widget.label,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              value,
            ],
          ),
          const SizedBox(height: 4),
          _slider(context),
        ],
      ),
    );
  }

  /// 与页眉页脚内边距一致的滑杆行：标签、减号、滑杆、加号、数值。
  Widget _stepperLayout(BuildContext context) {
    final enabled = widget.onCommitted != null;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget stepButton(IconData icon, double direction) => SizedBox(
      width: 30,
      height: 30,
      child: IconButton(
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        color: muted,
        onPressed: enabled ? () => _adjust(direction) : null,
        icon: Icon(icon),
      ),
    );
    return Row(
      children: [
        SizedBox(
          width: 60,
          child: AppText(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ),
        stepButton(CupertinoIcons.minus, -1),
        Expanded(child: _slider(context)),
        stepButton(CupertinoIcons.plus, 1),
        SizedBox(
          width: 52,
          child: AppText(
            widget.format(_draft),
            maxLines: 1,
            textAlign: TextAlign.end,
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ),
      ],
    );
  }
}

/// 页眉页脚入口的副标题：显示六槽当前配置摘要，未配置时提示可自定义。
String _headerFooterSummary(ReaderPreferences preferences) {
  String join(List<ReaderTip> tips) => tips
      .map((tip) => tip.value == ReaderTipValue.none ? '—' : tip.value.label)
      .join(' · ');
  if (!preferences.hasCustomHeaderFooter) {
    return '默认布局，可自定义页眉页脚六槽';
  }
  return [
    if (preferences.hasCustomHeaderTips) '页眉 ${join(preferences.headerTips)}',
    if (preferences.hasCustomFooterTips) '页脚 ${join(preferences.footerTips)}',
  ].join('   ');
}
