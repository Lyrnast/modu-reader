import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A user-facing failure while downloading a book source document.
class BookSourceImportException implements Exception {
  const BookSourceImportException(this.message, {this.permanent = false});

  final String message;

  /// 换一个 UA 或换一条候选链接再试也不会成功（404、内容不是 JSON 等）。
  /// 用显式标记代替字符串匹配，文案调整不会悄悄改变重试策略。
  final bool permanent;

  @override
  String toString() => message;
}

/// 从链接导入书源。与阅读（Legado）保持一致的行为：
///
/// * 接受 `http` / `https` 直链；
/// * 接受阅读的协议链接（`yuedu://booksource/importonline?src=…`、
///   `legado://import/booksource?src=…`，含 base64 与 URL 编码两种形态）；
/// * 一次可以粘贴多条链接，逐条尝试，第一条成功即返回；
/// * 同一地址会用多个 User-Agent 重试 —— 一部分书源站把非浏览器 UA 直接
///   302 到失效的 CDN，换 UA 就能拿到 JSON；
/// * 服务端把 Content-Type 错标成 `text/html` 时按内容嗅探，不直接判死。
class BookSourceDownloader {
  BookSourceDownloader({
    HttpClient Function()? clientFactory,
    this.timeout = const Duration(seconds: 45),
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  static const maxBytes = 128 * 1024 * 1024;

  /// 依次尝试的 User-Agent。第一个是大多数 Discuz / 静态站默认放行的桌面
  /// 浏览器 UA，后面两个用于站点做了 UA 分流的场景。
  static const _userAgents = <String>[
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    'Mozilla/5.0 (Linux; Android 14; Pixel 6) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    'Wenku/1.0',
  ];

  final HttpClient Function() _clientFactory;
  final Duration timeout;

  Future<String> fetch(String input) async {
    final candidates = expandInput(input);
    if (candidates.isEmpty) {
      throw const BookSourceImportException('请填写书源 JSON 链接，或直接粘贴书源 JSON');
    }
    BookSourceImportException? last;
    for (final uri in candidates) {
      for (final agent in _userAgents) {
        try {
          return await _fetchOnce(uri, agent);
        } on BookSourceImportException catch (error) {
          last = error;
          // 404 / 内容不是 JSON 这类确定性失败，换 UA 也不会变。
          if (error.permanent) break;
        }
      }
    }
    throw last ??
        const BookSourceImportException('无法下载书源，请检查网络和链接');
  }

  Future<String> _fetchOnce(Uri uri, String userAgent) async {
    final client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      // 整体超时包住「建连 + 收完响应体」：只对单个事件 timeout 的话，
      // 服务器慢慢滴流可以让请求永远不结束。
      return await _readBody(client, uri, userAgent).timeout(timeout);
    } on BookSourceImportException {
      rethrow;
    } on TimeoutException {
      throw const BookSourceImportException('下载书源超时，请检查网络后重试');
    } on IOException {
      throw const BookSourceImportException('无法下载书源，请检查网络和链接');
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _readBody(
    HttpClient client,
    Uri uri,
    String userAgent,
  ) async {
    final request = await client.getUrl(uri)
      ..followRedirects = true
      ..maxRedirects = 8;
    request.headers
      ..set(
        HttpHeaders.acceptHeader,
        'application/json, text/plain;q=0.9, */*;q=0.8',
      )
      ..set(HttpHeaders.userAgentHeader, userAgent)
      ..set(HttpHeaders.acceptLanguageHeader, 'zh-CN,zh;q=0.9');
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.drain<void>();
      if (response.statusCode == 404) {
        throw const BookSourceImportException(
          '下载书源失败：链接不存在（HTTP 404）',
          permanent: true,
        );
      }
      throw BookSourceImportException(
        '下载书源失败（HTTP ${response.statusCode}）',
        // 4xx 是链接本身的问题，换 UA 无用；5xx 值得重试。
        permanent: response.statusCode >= 400 && response.statusCode < 500,
      );
    }
    if (response.contentLength > maxBytes) {
      await response.drain<void>();
      throw const BookSourceImportException(
        '书源文件超过 128 MB',
        permanent: true,
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final part in response) {
      if (builder.length + part.length > maxBytes) {
        throw const BookSourceImportException(
          '书源文件超过 128 MB',
          permanent: true,
        );
      }
      builder.add(part);
    }
    final text = _decode(builder.takeBytes());
    // 只按内容判断：一部分书源站把 JSON 标成 text/html，也有 CDN 返回
    // 一个 HTML 壳再重定向。真正的网页一定以 '<' 开头，直接判失败。
    final head = text.trimLeft();
    if (head.isEmpty) {
      throw const BookSourceImportException('书源文件为空', permanent: true);
    }
    if (head.startsWith('<')) {
      throw const BookSourceImportException(
        '这个链接返回的是网页，不是书源 JSON',
        permanent: true,
      );
    }
    return text;
  }

  static String _decode(List<int> bytes) {
    try {
      final text = utf8.decode(bytes);
      return text.startsWith('\uFEFF') ? text.substring(1) : text;
    } on FormatException {
      throw const BookSourceImportException('书源文件不是 UTF-8 编码的 JSON');
    }
  }

  /// 把用户粘贴的内容拆成候选 URL 列表。
  ///
  /// 支持一行一条链接、阅读协议链接、以及 `…?src=<base64/URL编码的URL>`。
  static List<Uri> expandInput(String input) {
    final value = input.trim();
    if (value.isEmpty) return const [];
    final result = <Uri>[];
    final seen = <String>{};
    void add(String raw) {
      final uri = _parseSingle(raw);
      if (uri == null) return;
      final text = uri.toString();
      if (seen.add(text)) result.add(uri);
    }

    // 阅读协议：yuedu://booksource/importonline?src=… / legado://import/…
    for (final match in RegExp(
      r'(?:yuedu|legado)://[^\s"'
      "'"
      r']+',
    ).allMatches(value)) {
      final inner = _fromReaderScheme(match.group(0)!);
      if (inner != null) add(inner);
    }
    // 纯 URL
    for (final match in RegExp(r'https?://[^\s"'
            "'"
            r'<>]+')
        .allMatches(value)) {
      add(match.group(0)!);
    }
    // 整段就是一个 URL（上面没匹配到说明可能带奇怪字符）
    if (result.isEmpty) add(value);
    return result;
  }

  static String? _fromReaderScheme(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null) return null;
    String? decode(String? value) {
      if (value == null || value.isEmpty) return null;
      // 先按 base64 试（阅读的二维码/分享链接常用），失败再按 URL 编码。
      try {
        final text = utf8.decode(base64Url.decode(base64Url.normalize(value)));
        if (text.startsWith('http')) return text;
      } on Object {
        // 不是 base64。
      }
      final decoded = Uri.decodeComponent(value);
      return decoded.startsWith('http') ? decoded : null;
    }

    final query = uri.queryParameters;
    for (final key in const ['src', 'url', 'link', 'bookSourceUrl', 'data']) {
      final value = decode(query[key]);
      if (value != null) return value;
    }
    return null;
  }

  static Uri? _parseSingle(String input) {
    final value = input.trim();
    if (value.isEmpty || value.length > 4096) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }
}
