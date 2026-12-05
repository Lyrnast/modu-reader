import 'dart:convert';
import 'dart:io';

import 'package:charset/charset.dart' show gbk;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

typedef SubscriptionFeed = ({String title, List<SubscriptionArticle> articles});
typedef SubscriptionArticle = ({
  String title,
  String summary,
  String image,
  String published,
  Uri? link,
});
Uri? subscriptionUri(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri.removeFragment();
}

Future<SubscriptionFeed> fetchSubscriptionFeed(
  Uri uri, {
  Map<String, String> headers = const {},
}) async {
  const timeout = Duration(seconds: 20);
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  try {
    return await (() async {
      final request = await client.getUrl(uri);
      // 一部分 RSS 站按 UA / Accept 分流：不带浏览器 UA 会 403，或者只给
      // HTML 落地页。放宽 Accept 到 */*，并用 UA 拿真正的 feed。
      request
        ..followRedirects = true
        ..maxRedirects = 8;
      request.headers
        ..set(
          HttpHeaders.acceptHeader,
          'application/rss+xml, application/atom+xml, application/xml, '
              'text/xml;q=0.9, text/html;q=0.8, */*;q=0.7',
        )
        ..set(HttpHeaders.acceptLanguageHeader, 'zh-CN,zh;q=0.9');
      for (final entry in headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw FormatException('订阅源返回 HTTP ${response.statusCode}');
      }
      const maxBytes = 4 * 1024 * 1024;
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('订阅源内容超过 4 MB');
        }
        bytes.addAll(chunk);
      }
      final responseUri = response.redirects.fold(
        uri,
        (url, redirect) => url.resolveUri(redirect.location),
      );
      if (subscriptionUri(responseUri.toString()) == null) {
        throw const FormatException('订阅重定向地址无效');
      }
      final decoded = _decodeFeedBytes(bytes, response.headers.contentType);
      final feed = parseSubscriptionFeed(decoded, responseUri);
      final rewrite =
          response.headers.value('x-content-location') ??
          response.headers.value('content-location');
      final contentLocation = rewrite == null
          ? responseUri
          : responseUri.resolve(rewrite);
      return (
        title: feed.title,
        articles: [
          for (final article in feed.articles)
            (
              title: article.title,
              summary: article.summary,
              image: article.image,
              published: article.published,
              link: article.link == null
                  ? null
                  : contentLocation.resolveUri(article.link!),
            ),
        ],
      );
    })().timeout(timeout);
  } finally {
    client.close(force: true);
  }
}

SubscriptionFeed parseSubscriptionFeed(String source, Uri base) {
  final XmlElement root;
  try {
    final document = XmlDocument.parse(source);
    if (document.children.any((node) => node is XmlDoctype)) {
      throw const FormatException('订阅源包含不支持的文档类型声明');
    }
    root = document.rootElement;
  } on XmlException {
    throw const FormatException('订阅地址未返回有效的 RSS 或 Atom 内容');
  }

  final atom = root.name.local == 'feed';
  final channel = switch (root.name.local) {
    'feed' => root,
    'rss' => _element(root, 'channel'),
    _ => null,
  };
  if (channel == null) {
    throw const FormatException('订阅地址未返回有效的 RSS 或 Atom 内容');
  }

  final title = _element(channel, 'title')?.innerText.trim() ?? '';
  final entries = _elements(channel, atom ? 'entry' : 'item');
  final articles = [
    for (final entry in entries.take(200)) _parseArticle(entry, atom, base),
  ];
  return (title: title.isEmpty ? base.host : title, articles: articles);
}

SubscriptionArticle _parseArticle(XmlElement entry, bool atom, Uri base) {
  final title = _element(entry, 'title')?.innerText.trim() ?? '';
  final content = atom
      ? _element(entry, 'content') ?? _element(entry, 'summary')
      : _element(entry, 'encoded') ??
            _element(entry, 'content') ??
            _element(entry, 'description');
  final markup = content?.innerText ?? '';
  final fragment = html.parseFragment(markup);
  final summary = fragment.text?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  final rawImage = fragment.querySelector('img')?.attributes['src'] ?? '';
  var image = _resolveUri(base, rawImage)?.toString() ?? '';
  Uri? link;
  for (final candidate in _elements(entry, 'link')) {
    final relation = candidate.getAttribute('rel');

    final value =
        (atom ? candidate.getAttribute('href') ?? '' : candidate.innerText)
            .trim();
    final reference = value.isEmpty ? null : Uri.tryParse(value);
    if (reference == null) continue;
    final resolved = base.resolveUri(reference);
    if (atom && relation != null && relation != 'alternate') {
      if (relation == 'enclosure' &&
          subscriptionUri(resolved.toString()) != null) {
        final type = candidate.getAttribute('type') ?? '';
        if (image.isEmpty && type.startsWith('image/')) {
          image = resolved.toString();
        }
      }
      continue;
    }
    if (subscriptionUri(resolved.toString()) != null) {
      link = resolved;
      break;
    }
  }
  if (!atom && (image.isEmpty || link == null)) {
    for (final enclosure in _elements(entry, 'enclosure')) {
      final value = enclosure.getAttribute('url') ?? '';
      final resolved = _resolveUri(base, value);
      if (resolved == null) continue;
      final type = enclosure.getAttribute('type') ?? '';
      if (image.isEmpty && type.startsWith('image/')) {
        image = resolved.toString();
      }
      if (link == null &&
          (type.startsWith('audio/') || type.startsWith('video/'))) {
        link = resolved;
      }
    }
    final media = _elements(
      entry,
      'thumbnail',
    ).followedBy(_elements(entry, 'content'));
    for (final item in media) {
      if (image.isEmpty) {
        final value =
            item.getAttribute('url') ?? item.getAttribute('href') ?? '';
        image = _resolveUri(base, value)?.toString() ?? '';
      }
    }
  }
  final published = atom
      ? _element(entry, 'published')?.innerText.trim() ??
            _element(entry, 'updated')?.innerText.trim() ??
            ''
      : _element(entry, 'pubDate')?.innerText.trim() ??
            _element(entry, 'date')?.innerText.trim() ??
            '';
  return (
    title: title.isEmpty ? '未命名文章' : title,
    summary: summary,
    image: image,
    published: published,
    link: link,
  );
}

Uri? _resolveUri(Uri base, String value) {
  final reference = value.trim().isEmpty ? null : Uri.tryParse(value.trim());
  if (reference == null) return null;
  final resolved = base.resolveUri(reference);
  return subscriptionUri(resolved.toString()) == null ? null : resolved;
}

Iterable<XmlElement> _elements(XmlElement parent, String name) =>
    parent.childElements.where((element) => element.name.local == name);

XmlElement? _element(XmlElement parent, String name) =>
    _elements(parent, name).firstOrNull;

/// 解码订阅源字节。
///
/// Dart 的 `Encoding.getByName` 只认 utf-8 / latin1 / ascii，中文 RSS 常见的
/// `Content-Type: text/xml; charset=gbk`（或 gb2312/gb18030）会返回 null，
/// 直接按 UTF-8 解会抛 FormatException，于是整条订阅「加载失败」。这里先看
/// 响应头，再看文档前 512 字节里的 `encoding="..."`，命中中文编码就交给
/// `package:charset` 的 gbk 解码器（GB18030 是 GBK 的超集，允许替换字符）。
String _decodeFeedBytes(List<int> bytes, ContentType? contentType) {
  final declared = <String>[
    if (contentType?.charset case final charset? when charset.trim().isNotEmpty)
      charset.trim(),
  ];
  final head = latin1.decode(
    bytes.length <= 512 ? bytes : bytes.sublist(0, 512),
    allowInvalid: true,
  );
  declared.addAll(
    RegExp(
      r'''encoding\s*=\s*["']([A-Za-z0-9_\-]+)["']''',
      caseSensitive: false,
    ).allMatches(head).map((match) => match.group(1)!),
  );
  for (final name in declared) {
    final lower = name.toLowerCase();
    if (lower == 'gbk' ||
        lower == 'gb2312' ||
        lower == 'gb18030' ||
        lower == 'cp936' ||
        lower == 'x-gbk') {
      return gbk.decode(bytes, allowMalformed: true);
    }
    final encoding = Encoding.getByName(name);
    if (encoding != null) return encoding.decode(bytes);
  }
  return utf8.decode(bytes, allowMalformed: true);
}