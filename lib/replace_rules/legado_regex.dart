/// Legado(Android) 的净化规则用 Java/Kotlin `Regex`（即 `java.util.regex`），
/// 与 Dart `RegExp` 在「编译选项」和「语法」两层都不一样。直接把 pattern 丢给
/// Dart 会出现两类问题：
///
///  * 编译期报错：`(?i)`/`(?m)`/`(?s)` 内联标志、`(?>…)` 原子组、`*+`/`++`/`?+`
///    占有量词、`[[:alpha:]]` POSIX 类。
///  * 更危险的是**静默错配**：Dart 把 `\R`、`\h`、`\v`、`\A`、`\z`、`\Z`、`\G`、
///    `\X` 当成「转义普通字母」，规则不报错却永远匹配不到；`\p{P}` 不传 unicode
///    标志时同样静默失效；非多行模式下 Java 的 `$` 还能匹配输入末尾换行之前，
///    Dart 只认严格末尾。
///
/// 本类把 Legado pattern 逐字符翻译成 Dart 能正确执行的等价表达式，并把 Java 的
/// 内联标志映射到 `RegExp` 的构造参数（`caseSensitive`/`multiLine`/`dotAll`）。
class LegadoRegex {
  LegadoRegex._({
    required this.source,
    required this.pattern,
    required this.expression,
    required this.warnings,
    required this.unicode,
  });

  /// 用户填写的原始 pattern（Legado/Java 语法）。
  final String source;

  /// 翻译后的 Dart pattern，用于诊断展示。
  final String pattern;

  final RegExp expression;

  /// 语义降级说明：翻译成功但行为与 Java 不完全一致的地方。
  final List<String> warnings;

  final bool unicode;

  /// 从内联标志推导出的最终编译选项（诊断用）。
  bool get ignoreCase => expression.isCaseSensitive == false;
  bool get multiLine => expression.isMultiLine;
  bool get dotAll => expression.isDotAll;

  static const cacheLimit = 512;
  static final Map<String, LegadoRegex?> _cache = {};

  static void clearCache() => _cache.clear();

  /// 编译并缓存；失败返回 null（调用方跳过该规则，保持原文）。
  static LegadoRegex? resolve(String source) {
    if (_cache.containsKey(source)) return _cache[source];
    final compiled = tryCompile(source);
    if (_cache.length >= cacheLimit) _cache.clear();
    _cache[source] = compiled;
    return compiled;
  }

  /// 编译一次，`problems` 回填与 Legado 语义不一致的提示。
  static LegadoRegex? tryCompile(String source, {List<String>? problems}) {
    final warnings = <String>[];
    try {
      final translator = _Translator(source, warnings);
      final translated = translator.translate();
      final expression = RegExp(
        translated,
        caseSensitive: !translator.ignoreCase,
        multiLine: translator.multiLine,
        dotAll: translator.dotAll,
        unicode: translator.unicode,
      );
      problems?.addAll(warnings);
      return LegadoRegex._(
        source: source,
        pattern: translated,
        expression: expression,
        warnings: List.unmodifiable(warnings),
        unicode: translator.unicode,
      );
    } on FormatException catch (error) {
      problems?.add(_friendly(error.message.toString()));
      problems?.addAll(warnings);
      return null;
    } on Object catch (error) {
      problems?.add(_friendly('$error'));
      return null;
    }
  }

  static String _friendly(String message) {
    final text = message.replaceFirst('FormatException: ', '').trim();
    return text.isEmpty ? '正则表达式无法编译' : text;
  }
}

/// 替换串模板。Java 的 `Matcher.appendReplacement` 语义：`$N`、`${name}`、
/// `\` 转义下一个字符、`$$` 为字面 `$`。本项目历史上还支持 `$&`，继续兼容
/// （Legado 的 JS 分支同样用它表达整段匹配）。
class ReplacementTemplate {
  ReplacementTemplate._(this.source, this._tokens);

  final String source;
  final List<_Token> _tokens;

  /// `@js:` 脚本不是模板，由引擎单独处理。
  bool get isScript => source.trimLeft().startsWith('@js:');

  static ReplacementTemplate compile(String source) {
    final tokens = <_Token>[];
    final literal = StringBuffer();

    void flush() {
      if (literal.isEmpty) return;
      tokens.add(_Token.literal(literal.toString()));
      literal.clear();
    }

    var index = 0;
    while (index < source.length) {
      final char = source[index];
      if (char == r'\') {
        // Java：反斜杠转义下一个字符；末尾孤立的反斜杠按字面处理。
        if (index + 1 < source.length) {
          literal.write(source[index + 1]);
          index += 2;
        } else {
          literal.write(r'\');
          index++;
        }
        continue;
      }
      if (char != r'$') {
        literal.write(char);
        index++;
        continue;
      }
      if (index + 1 >= source.length) {
        literal.write(r'$');
        index++;
        continue;
      }
      final next = source[index + 1];
      if (next == r'$') {
        literal.write(r'$');
        index += 2;
        continue;
      }
      if (next == '&') {
        flush();
        tokens.add(const _Token.group(0));
        index += 2;
        continue;
      }
      if (next == '{') {
        final close = source.indexOf('}', index + 2);
        if (close < 0) {
          literal.write(r'$');
          index++;
          continue;
        }
        final name = source.substring(index + 2, close);
        final group = int.tryParse(name);
        if (group != null) {
          flush();
          tokens.add(_Token.group(group));
        } else if (name.isNotEmpty) {
          flush();
          tokens.add(_Token.named(name));
        } else {
          literal.write(source.substring(index, close + 1));
        }
        index = close + 1;
        continue;
      }
      var end = index + 1;
      while (end < source.length &&
          source.codeUnitAt(end) >= 0x30 &&
          source.codeUnitAt(end) <= 0x39) {
        end++;
      }
      if (end == index + 1) {
        literal.write(r'$');
        index++;
        continue;
      }
      flush();
      tokens.add(_Token.group(int.parse(source.substring(index + 1, end))));
      index = end;
    }
    flush();
    return ReplacementTemplate._(source, tokens);
  }

  String expand(Match match) {
    final result = StringBuffer();
    final named = match is RegExpMatch ? match : null;
    for (final token in _tokens) {
      switch (token.kind) {
        case _TokenKind.literal:
          result.write(token.value);
        case _TokenKind.group:
          final index = token.group;
          if (index <= match.groupCount) result.write(match.group(index) ?? '');
        case _TokenKind.named:
          result.write(named?.namedGroup(token.value) ?? '');
      }
    }
    return result.toString();
  }
}

enum _TokenKind { literal, group, named }

class _Token {
  const _Token.literal(this.value)
    : kind = _TokenKind.literal,
      group = 0;
  const _Token.group(this.group)
    : kind = _TokenKind.group,
      value = '';
  const _Token.named(this.value)
    : kind = _TokenKind.named,
      group = 0;

  final _TokenKind kind;
  final String value;
  final int group;
}

/// 扫描并翻译 Legado pattern。
class _Translator {
  _Translator(this.source, this.warnings);

  final String source;
  final List<String> warnings;
  final StringBuffer _out = StringBuffer();

  bool ignoreCase = false;
  bool multiLine = false;
  bool dotAll = false;
  bool unicode = false;

  int _index = 0;

  /// Java 非多行 `$`：匹配输入末尾，也匹配末尾换行之前；Dart 只认严格末尾。
  static const _javaDollar =
      r'(?=(?:\r\n|[\n\r\u0085\u2028\u2029])?(?![\s\S]))';
  static const _absoluteStart = r'(?<![\s\S])';
  static const _absoluteEnd = r'(?![\s\S])';
  static const _lineBreak = r'(?:\r\n|[\n\x0B\f\r\u0085\u2028\u2029])';

  String translate() {
    _consumeLeadingFlags();
    while (_index < source.length) {
      final char = source[_index];
      if (char == r'\') {
        _escape();
      } else if (char == '[') {
        _out.write(_characterClass());
      } else if (char == '(') {
        _group();
      } else if (char == r'$') {
        _out.write(multiLine ? r'$' : _javaDollar);
        _index++;
      } else if ((char == '*' || char == '+' || char == '?' || char == '}') &&
          _index + 1 < source.length &&
          source[_index + 1] == '+') {
        // Java 占有量词 `*+ ++ ?+ {n,m}+`：Dart 无对应语法，降级为贪婪量词。
        if (warnings.length < 8) warnings.add('占有量词 (如 *+) 已降级为贪婪匹配');
        _out.write(char);
        _index += 2;
      } else {
        _out.write(char);
        _index++;
      }
    }
    return _out.toString();
  }

  /// 开头连续的 `(?i)`、`(?ms)`、`(?im-s)` 只在开头出现时提升为编译参数。
  void _consumeLeadingFlags() {
    final head = RegExp(r'^\(\?([imsxuUd]*)(?:-([imsxuUd]*))?\)');
    var match = head.firstMatch(source.substring(_index));
    while (match != null) {
      _applyFlags(match.group(1) ?? '', match.group(2) ?? '', atStart: true);
      _index += match.end;
      match = head.firstMatch(source.substring(_index));
    }
  }

  void _applyFlags(String on, String off, {required bool atStart}) {
    if (on.isEmpty && off.isEmpty) return;
    if (!atStart && warnings.length < 8) {
      warnings.add('内联标志不在表达式开头，Dart 只能按全局生效');
    }
    if (on.contains('i') || off.contains('i')) ignoreCase = !off.contains('i');
    if (on.contains('m') || off.contains('m')) multiLine = !off.contains('m');
    if (on.contains('s') || off.contains('s')) dotAll = !off.contains('s');
    if (on.contains('x') && warnings.length < 8) {
      warnings.add('已忽略 (?x) 注释模式');
    }
    if ((on.contains('U') || off.contains('U')) && warnings.length < 8) {
      warnings.add(r'已忽略 (?U)：Dart 无法开启 Unicode 版 \w');
    }
  }

  void _escape() {
    if (_index + 1 >= source.length) {
      _out.write(r'\');
      _index++;
      return;
    }
    final code = source[_index + 1];
    switch (code) {
      case 'Q':
        _quoteSection();
      case 'R':
        _out.write(_lineBreak);
        _index += 2;
      case 'h':
        _out.write(r'[ \t\u00A0\u1680\u180E\u2000-\u200A\u202F\u205F\u3000]');
        _index += 2;
      case 'H':
        _out.write(
          r'[^ \t\u00A0\u1680\u180E\u2000-\u200A\u202F\u205F\u3000]',
        );
        _index += 2;
      case 'v':
        _out.write(r'[\n\x0B\f\r\u0085\u2028\u2029]');
        _index += 2;
      case 'V':
        _out.write(r'[^\n\x0B\f\r\u0085\u2028\u2029]');
        _index += 2;
      case 'A':
        _out.write(_absoluteStart);
        _index += 2;
      case 'z':
        _out.write(_absoluteEnd);
        _index += 2;
      case 'Z':
        _out.write(_javaDollar);
        _index += 2;
      case 'G':
        if (warnings.length < 8) warnings.add(r'已把 \G 近似为输入开头');
        _out.write(_absoluteStart);
        _index += 2;
      case 'X':
        if (warnings.length < 8) warnings.add(r'已把 \X 近似为单个字符');
        _out.write(r'[\s\S]');
        _index += 2;
      case 'p':
      case 'P':
        final property = _propertyAt(_index);
        if (property == null) {
          _out.write(r'\p');
          _index += 2;
        } else {
          _out.write(property.text);
          _index = property.next;
        }
      case 'x' when _index + 2 < source.length && source[_index + 2] == '{':
        unicode = true;
        _out.write(r'\u{');
        _index += 3;
      default:
        _out
          ..write(r'\')
          ..write(code);
        _index += 2;
    }
  }

  void _quoteSection() {
    final end = source.indexOf(r'\E', _index + 2);
    final stop = end < 0 ? source.length : end;
    _out.write(_escapeLiteral(source.substring(_index + 2, stop)));
    _index = end < 0 ? source.length : end + 2;
  }

  static String _escapeLiteral(String text, {bool inClass = false}) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      if (r'\^$.*+?()[]{}|'.contains(char)) {
        buffer
          ..write(r'\')
          ..write(char);
      } else if (inClass && (char == '-' || char == ']' || char == '^')) {
        buffer
          ..write(r'\')
          ..write(char);
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  ({String text, int next})? _propertyAt(int index) {
    final start = source.indexOf('{', index + 2);
    if (start != index + 2) {
      if (warnings.length < 8) warnings.add(r'已忽略缺少 {...} 的 \p');
      return null;
    }
    final close = source.indexOf('}', start);
    if (close < 0) return null;
    final name = source.substring(start + 1, close).trim();
    final mapped = _mapProperty(name);
    if (mapped == null) {
      throw FormatException(r'不支持的 Unicode 属性 \p{' '$name}');
    }
    unicode = true;
    final negated = source[index + 1] == 'P';
    return (
      text: '${negated ? r'\P{' : r'\p{'}$mapped}',
      next: close + 1,
    );
  }

  static const _scripts = {
    'Latin',
    'Greek',
    'Cyrillic',
    'Han',
    'Hiragana',
    'Katakana',
    'Hangul',
    'Thai',
    'Arabic',
    'Hebrew',
    'Devanagari',
    'Armenian',
    'Georgian',
    'Bengali',
    'Tamil',
    'Telugu',
    'Kannada',
    'Malayalam',
    'Gujarati',
    'Gurmukhi',
    'Oriya',
    'Sinhala',
    'Khmer',
    'Lao',
    'Myanmar',
    'Tibetan',
    'Mongolian',
    'Ethiopic',
    'Cherokee',
  };

  static String? _mapProperty(String name) {
    if (name.isEmpty) return null;
    if (name.contains('=')) return name;
    if (_scripts.contains(name)) return 'sc=$name';
    if (name.startsWith('Is')) {
      final stripped = name.substring(2);
      if (_scripts.contains(stripped)) return 'sc=$stripped';
      return switch (stripped) {
        'Alphabetic' => 'L',
        'Digit' => 'Nd',
        'Punctuation' => 'P',
        'White_Space' || 'Whitespace' => 'Z',
        _ => null,
      };
    }
    if (name.startsWith('In')) {
      final block = name.substring(2);
      return _scripts.contains(block) ? 'sc=$block' : null;
    }
    return switch (name) {
      'javaLowerCase' || 'Lower' => 'Ll',
      'javaUpperCase' || 'Upper' => 'Lu',
      'javaAlphabetic' => 'L',
      'javaDigit' => 'Nd',
      'javaWhitespace' => 'Z',
      'javaMirrored' => null,
      _ => name,
    };
  }

  String _characterClass() {
    final buffer = StringBuffer('[');
    var index = _index + 1;
    if (index < source.length && source[index] == '^') {
      buffer.write('^');
      index++;
    }
    if (index < source.length && source[index] == ']') {
      buffer.write(r'\]');
      index++;
    }
    var closed = false;
    while (index < source.length) {
      final char = source[index];
      if (char == r'\') {
        final handled = _classEscape(index);
        if (handled != null) {
          buffer.write(handled.text);
          index = handled.next;
        } else {
          buffer
            ..write(char)
            ..write(source[index + 1]);
          index += 2;
        }
        continue;
      }
      if (char == '[' &&
          index + 1 < source.length &&
          source[index + 1] == ':') {
        final close = source.indexOf(':]', index + 2);
        if (close > 0) {
          final name = source.substring(index + 2, close);
          final body = _posix[name];
          if (body == null) {
            throw FormatException('不支持的字符类 [[:$name:]]');
          }
          buffer.write(body);
          index = close + 2;
          continue;
        }
      }
      if (char == '&' &&
          index + 1 < source.length &&
          source[index + 1] == '&' &&
          warnings.length < 8) {
        warnings.add('Java 字符类交集 && 在 Dart 无等价语法，已按字面处理');
      }
      if (char == ']') {
        closed = true;
        index++;
        break;
      }
      buffer.write(char);
      index++;
    }
    if (!closed) throw const FormatException('字符类未闭合');
    buffer.write(']');
    _index = index;
    return buffer.toString();
  }

  static const _posix = {
    'alpha': 'a-zA-Z',
    'digit': '0-9',
    'alnum': 'a-zA-Z0-9',
    'upper': 'A-Z',
    'lower': 'a-z',
    'space': r' \t\n\x0B\f\r',
    'blank': r' \t',
    'punct': r'!-/:-@\[-`{-~',
    'xdigit': '0-9A-Fa-f',
    'cntrl': r'\x00-\x1F\x7F',
    'graph': r'\x21-\x7E',
    'print': r'\x20-\x7E',
    'word': r'\w',
  };

  ({String text, int next})? _classEscape(int index) {
    if (index + 1 >= source.length) return null;
    switch (source[index + 1]) {
      case 'h':
        return (
          text: r' \t\u00A0\u1680\u180E\u2000-\u200A\u202F\u205F\u3000',
          next: index + 2,
        );
      case 'v':
        return (text: r'\n\x0B\f\r\u0085\u2028\u2029', next: index + 2);
      case 'Q':
        final end = source.indexOf(r'\E', index + 2);
        final stop = end < 0 ? source.length : end;
        return (
          text: _escapeLiteral(
            source.substring(index + 2, stop),
            inClass: true,
          ),
          next: end < 0 ? source.length : end + 2,
        );
      case 'p':
      case 'P':
        return _propertyAt(index);
      case 'x' when index + 2 < source.length && source[index + 2] == '{':
        unicode = true;
        return (text: r'\u{', next: index + 3);
      default:
        return null;
    }
  }

  void _group() {
    if (source.startsWith('(?#', _index)) {
      final close = source.indexOf(')', _index + 3);
      _index = close < 0 ? source.length : close + 1;
      return;
    }
    if (source.startsWith('(?>', _index)) {
      if (warnings.length < 8) warnings.add('原子组 (?>…) 已降级为普通组');
      _out.write('(?:');
      _index += 3;
      return;
    }
    final flagMatch = RegExp(
      r'^\(\?([imsxuUd]*)(?:-([imsxuUd]*))?([:)])',
    ).firstMatch(source.substring(_index));
    if (flagMatch != null) {
      final on = flagMatch.group(1) ?? '';
      final off = flagMatch.group(2) ?? '';
      if (on.isNotEmpty || off.isNotEmpty) {
        _applyFlags(on, off, atStart: false);
        _out.write(flagMatch.group(3) == ':' ? '(?:' : '');
        _index += flagMatch.end;
        return;
      }
    }
    _out.write('(');
    _index++;
  }
}
