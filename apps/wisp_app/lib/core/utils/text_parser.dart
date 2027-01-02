// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/display/hover_underline.dart';

class TextParser {
  static final RegExp _anchorTagRegex = RegExp(
    r'<a\b([^>]*)>(.*?)</a>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _attributeRegex = RegExp(
    r'''(\w+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _htmlEntityRegex = RegExp(
    r'&(#x?[0-9A-Fa-f]+|[A-Za-z]+);',
  );

  static const Set<PlaybackContextType> _supportedContextTypes = {
    PlaybackContextType.artist,
    PlaybackContextType.album,
    PlaybackContextType.playlist,
  };
  static const Set<String> _ignoredUriSchemes = {
    'http',
    'https',
    'mailto',
    'tel',
    'javascript',
    'data',
  };
  static final RegExp _cartridgeSchemeRegex = RegExp(
    r'^[a-zA-Z][a-zA-Z0-9_-]*$',
  );

  const TextParser._();

  static bool needsParsing(String input) {
    return (_anchorTagRegex.hasMatch(input) ||
        _htmlEntityRegex.hasMatch(input));
  }

  static final RegExp _singleNewlineRegex = RegExp(r'(?<!\n)\n(?!\n)');

  static List<InlineSpan> parse(
    BuildContext context,
    String input, {
    TextStyle? style,
    TextStyle? linkStyle,
  }) {
    final spans = <InlineSpan>[];
    if (!input.contains('<')) {
      _appendTextSpan(spans, input, style);
      return spans;
    }
    var currentIndex = 0;
    TextStyle? resolvedLinkStyle;

    for (final match in _anchorTagRegex.allMatches(input)) {
      if (match.start > currentIndex) {
        _appendTextSpan(
          spans,
          input.substring(currentIndex, match.start),
          style,
        );
      }

      final attributes = _parseAttributes(match.group(1) ?? '');
      final href = attributes['href'];
      final innerText = decodeHtmlEntities(match.group(2) ?? '');
      final cartridgeLink = _parseCartridgeLink(href);

      if (cartridgeLink != null &&
          _supportedContextTypes.contains(cartridgeLink.type)) {
        resolvedLinkStyle ??= (style ?? DefaultTextStyle.of(context).style)
            .merge(
              linkStyle ??
                  TextStyle(color: Theme.of(context).colorScheme.primary),
            );
        final linkTextStyle = resolvedLinkStyle;
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: HoverUnderline(
              onTap: () => AppNavigation.instance.openPlaybackContext(
                context,
                contextType: cartridgeLink.type,
                contextId: cartridgeLink.id,
                contextName: innerText,
                source: cartridgeLink.source,
              ),
              builder: (isHovering) {
                return Text(
                  innerText,
                  style: linkTextStyle.copyWith(
                    decoration: isHovering
                        ? TextDecoration.underline
                        : TextDecoration.none,
                    decorationColor: linkTextStyle.color,
                  ),
                );
              },
            ),
          ),
        );
      } else {
        _appendTextSpan(spans, innerText, style);
      }

      currentIndex = match.end;
    }

    if (currentIndex < input.length) {
      _appendTextSpan(spans, input.substring(currentIndex), style);
    }

    return spans;
  }

  static Widget build(
    BuildContext context,
    String input, {
    TextStyle? style,
    TextStyle? linkStyle,
    TextAlign textAlign = TextAlign.start,
    TextDirection? textDirection,
    bool softWrap = true,
    TextOverflow? overflow,
    int? maxLines,
  }) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final effectiveOverflow =
        overflow ?? (maxLines != null ? TextOverflow.ellipsis : TextOverflow.clip);
    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: parse(context, input, style: baseStyle, linkStyle: linkStyle),
      ),
      textAlign: textAlign,
      textDirection: textDirection,
      softWrap: softWrap,
      overflow: effectiveOverflow,
      maxLines: maxLines,
    );
  }

  static void _appendTextSpan(
    List<InlineSpan> spans,
    String text,
    TextStyle? style,
  ) {
    if (text.isEmpty) {
      return;
    }

    spans.add(TextSpan(text: decodeHtmlEntities(text), style: style));
  }

  static Map<String, String> _parseAttributes(String rawAttributes) {
    final attributes = <String, String>{};

    for (final match in _attributeRegex.allMatches(rawAttributes)) {
      final name = (match.group(1) ?? '').toLowerCase();
      final value = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
      if (name.isNotEmpty) {
        attributes[name] = decodeHtmlEntities(value);
      }
    }

    return attributes;
  }

  static _CartridgeContextLink? _parseCartridgeLink(String? href) {
    if (href == null || href.isEmpty) {
      return null;
    }

    final parts = href.split(':');
    if (parts.length < 3) {
      return null;
    }

    final source = parts.first.trim().toLowerCase();
    if (!_cartridgeSchemeRegex.hasMatch(source) ||
        _ignoredUriSchemes.contains(source)) {
      return null;
    }

    final type = PlaybackContextType.values.firstWhere(
      (t) => t.name.toLowerCase() == parts[1].toLowerCase(),
      orElse: () => PlaybackContextType.unknown,
    );
    final id = parts.sublist(2).join(':');
    if (type == PlaybackContextType.unknown || id.isEmpty) {
      return null;
    }

    return _CartridgeContextLink(type: type, id: id, source: source);
  }

  static String decodeHtmlEntities(String input) {
    if (!input.contains('&')) {
      return input;
    }

    var current = input;
    for (var pass = 0; pass < 2; pass++) {
      final buffer = StringBuffer();
      var currentIndex = 0;
      var changed = false;

      for (final match in _htmlEntityRegex.allMatches(current)) {
        buffer.write(current.substring(currentIndex, match.start));
        final raw = match.group(0) ?? '';
        final decoded = _decodeHtmlEntity(match.group(1) ?? '');
        if (decoded != raw) {
          changed = true;
        }
        buffer.write(decoded);
        currentIndex = match.end;
      }

      if (currentIndex < current.length) {
        buffer.write(current.substring(currentIndex));
      }

      current = buffer.toString();
      if (!changed || !current.contains('&')) {
        break;
      }
    }

    return current;
  }

  static String _decodeHtmlEntity(String entity) {
    switch (entity.toLowerCase()) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
      case '#39':
        return '\'';
      case 'nbsp':
        return ' ';
      case 'rsquo':
        return '’';
      case 'lsquo':
        return '‘';
      case 'rdquo':
        return '”';
      case 'ldquo':
        return '“';
      case 'mdash':
        return '—';
      case 'ndash':
        return '–';
      case 'hellip':
        return '…';
      case 'bull':
        return '•';
      case 'middot':
        return '·';
      case 'copy':
        return '©';
      case 'reg':
        return '®';
      case 'trade':
        return '™';
      default:
        if (entity.startsWith('#x') || entity.startsWith('#X')) {
          final codePoint = int.tryParse(entity.substring(2), radix: 16);
          if (codePoint != null) {
            return String.fromCharCode(codePoint);
          }
        } else if (entity.startsWith('#')) {
          final codePoint = int.tryParse(entity.substring(1));
          if (codePoint != null) {
            return String.fromCharCode(codePoint);
          }
        }

        return '&$entity;';
    }
  }
}

class _CartridgeContextLink {
  final PlaybackContextType type;
  final String id;
  final String source;

  const _CartridgeContextLink({
    required this.type,
    required this.id,
    required this.source,
  });
}

List<InlineSpan> parseText(
  BuildContext context,
  String input, {
  TextStyle? style,
  TextStyle? linkStyle,
}) {
  return TextParser.parse(context, input, style: style, linkStyle: linkStyle);
}

Widget buildParsedText(
  BuildContext context,
  String input, {
  TextStyle? style,
  TextStyle? linkStyle,
  TextAlign textAlign = TextAlign.start,
  TextDirection? textDirection,
  bool softWrap = true,
  TextOverflow? overflow,
  int? maxLines,
}) {
  return TextParser.build(
    context,
    input,
    style: style,
    linkStyle: linkStyle,
    textAlign: textAlign,
    textDirection: textDirection,
    softWrap: softWrap,
    overflow: overflow,
    maxLines: maxLines,
  );
}

String removeUselessSingleNewlines(String input) {
  return input.replaceAll(TextParser._singleNewlineRegex, ' ');
}