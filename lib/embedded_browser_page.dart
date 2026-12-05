import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_interactions.dart';
import 'app_ui.dart';
import 'feature_pages.dart';

/// 应用内网页 / 视频浏览页。
///
/// 订阅源里 `singleUrl` 的「网页型」条目、以及文章正文规则失效时的兜底，
/// 都用这一页承载：脚本、视频、DOM 存储全部放开，交互上只拦掉非 http(s)
/// 的跳转（`intent://`、`market://`、自定义 scheme），避免点广告就被带走。
class EmbeddedBrowserPage extends StatefulWidget {
  const EmbeddedBrowserPage({
    super.key,
    required this.uri,
    required this.title,
    required this.reduceMotion,
    this.code = 'SUBSCRIPTIONS / WEB',
  });

  final Uri uri;
  final String title;
  final bool reduceMotion;
  final String code;

  @override
  State<EmbeddedBrowserPage> createState() => _EmbeddedBrowserPageState();
}

class _EmbeddedBrowserPageState extends State<EmbeddedBrowserPage> {
  InAppWebViewController? _controller;
  double _progress = 0;
  bool _failed = false;
  bool _leaving = false;

  Future<void> _openExternal() async {
    final target = await _controller?.getUrl() ?? widget.uri;
    if (await launchUrl(target, mode: LaunchMode.externalApplication)) return;
    if (!mounted) return;
    showNovelFeedback(
      context,
      '没有可用的浏览器',
      reduceMotion: widget.reduceMotion,
    );
  }

  Future<void> _copyAddress() async {
    final target = await _controller?.getUrl() ?? widget.uri;
    await Clipboard.setData(ClipboardData(text: target.toString()));
    if (!mounted) return;
    showNovelFeedback(context, '已复制网页地址', reduceMotion: widget.reduceMotion);
  }

  Future<void> _goBack() async {
    final controller = _controller;
    if (controller == null) return;
    if (await controller.canGoBack()) {
      await controller.goBack();
      return;
    }
    if (!mounted) return;
    showNovelFeedback(context, '已经是第一页了', reduceMotion: widget.reduceMotion);
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_leave());
    },
    child: ArchiveFeaturePage(
      title: widget.title,
      code: widget.code,
      onBack: () => unawaited(_leave()),
      actions: [
        _actionMenu(
          label: '网页菜单',
          reduceMotion: widget.reduceMotion,
          items: [
            (action: 'back', title: '返回上一页', icon: CupertinoIcons.chevron_back),
            (action: 'reload', title: '重新加载', icon: CupertinoIcons.arrow_clockwise),
            (action: 'external', title: '在系统浏览器打开', icon: CupertinoIcons.compass),
            (action: 'copy', title: '复制网页地址', icon: CupertinoIcons.doc_on_doc),
          ],
          onSelect: (action) async {
            switch (action) {
              case 'back':
                await _goBack();
              case 'reload':
                setState(() => _failed = false);
                await _controller?.reload();
              case 'external':
                await _openExternal();
              case 'copy':
                await _copyAddress();
            }
          },
        ),
      ],
      child: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + FrostedHeader.toolbarHeight,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 2,
              child: _progress >= 1 || _failed
                  ? null
                  : LinearProgressIndicator(value: _progress),
            ),
            Expanded(
              child: _failed
                  ? ContentNotice(
                      icon: CupertinoIcons.exclamationmark_triangle,
                      title: '网页打不开',
                      message:
                          '这个地址可能已经搬迁、需要登录，或者当前网络访问不到。'
                          '可以换系统浏览器再试一次。',
                      actionLabel: '重新加载',
                      onRetry: () {
                        setState(() => _failed = false);
                        unawaited(_controller?.reload());
                      },
                      secondaryAction: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: GlassTextButton(
                          onPressed: () => unawaited(_openExternal()),
                          child: const AppText('在系统浏览器打开'),
                        ),
                      ),
                    )
                  : InAppWebView(
                      initialUrlRequest: URLRequest(url: WebUri(widget.uri.toString())),
                      initialSettings: InAppWebViewSettings(
                        useShouldOverrideUrlLoading: true,
                        javaScriptEnabled: true,
                        domStorageEnabled: true,
                        mediaPlaybackRequiresUserGesture: false,
                        allowsInlineMediaPlayback: true,
                        supportMultipleWindows: false,
                        javaScriptCanOpenWindowsAutomatically: false,
                        thirdPartyCookiesEnabled: true,
                        allowFileAccess: false,
                        allowContentAccess: false,
                        cacheEnabled: true,
                        transparentBackground: false,
                        useHybridComposition: true,
                        supportZoom: true,
                        builtInZoomControls: true,
                        displayZoomControls: false,
                        verticalScrollBarEnabled: false,
                        horizontalScrollBarEnabled: false,
                        // 订阅源常是 http 站点，内嵌的播放器/图片多半是 https 或反过来，
                        // 不放开混合内容会让视频封面和控制条直接加载失败。
                        mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
                        allowFileAccessFromFileURLs: false,
                        allowUniversalAccessFromFileURLs: false,
                        geolocationEnabled: false,
                      ),
                      onWebViewCreated: (controller) => _controller = controller,
                      onProgressChanged: (_, progress) {
                        if (!mounted || _progress == progress / 100) return;
                        setState(() => _progress = progress / 100);
                      },
                      onLoadStop: (_, _) {
                        if (!mounted || !_failed) return;
                        setState(() => _failed = false);
                      },
                      onReceivedError: (_, request, error) {
                        final main = request.isForMainFrame ?? false;
                        if (!mounted || !main || error.type == WebResourceErrorType.CANCELLED) {
                          return;
                        }
                        setState(() => _failed = true);
                      },
                      shouldOverrideUrlLoading: (_, action) async {
                        final target = action.request.url;
                        if (target == null) return NavigationActionPolicy.CANCEL;
                        final scheme = target.scheme.toLowerCase();
                        if (scheme == 'http' || scheme == 'https') {
                          return NavigationActionPolicy.ALLOW;
                        }
                        // intent:// / market:// / tg:// 这类一律不接管，交给用户自己决定。
                        return NavigationActionPolicy.CANCEL;
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

typedef _ActionItem = ({String action, String title, IconData icon});

Widget _actionMenu({
  required String label,
  required bool reduceMotion,
  required List<_ActionItem> items,
  required Future<void> Function(String action) onSelect,
}) => GlassMenuAnchor(
  child: Builder(
    builder: (anchor) => GlassIconButton(
      icon: CupertinoIcons.ellipsis,
      label: label,
      onPressed: () async {
        final action = await showGlassMenu<String>(
          context: anchor,
          reduceMotion: reduceMotion,
          builder: (menu) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, item) in items.indexed)
                GlassMenuItem(
                  label: item.title,
                  icon: item.icon,
                  order: index,
                  onPressed: () => Navigator.pop(menu, item.action),
                ),
            ],
          ),
        );
        if (action != null && anchor.mounted) await onSelect(action);
      },
    ),
  ),
);
