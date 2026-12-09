import 'package:xml/xml.dart' as xml;

import 'text_utils.dart';

class RssEpisode {
  final String id;
  final String title;
  final String link;
  final String enclosure;
  final String description;
  final String duration;
  final String pubDate;

  const RssEpisode({
    required this.id,
    required this.title,
    required this.link,
    required this.enclosure,
    required this.description,
    required this.duration,
    required this.pubDate,
  });
}

class RssFeed {
  final String title;
  final String description;
  final String link;
  final String image;
  final String feedUrl;
  final List<RssEpisode> episodes;

  const RssFeed({
    required this.title,
    required this.description,
    required this.link,
    required this.image,
    required this.feedUrl,
    required this.episodes,
  });
}

class RssParser {
  /// 解析 RSS 2.0 或 Atom feed。解析失败时抛出带中文说明的 [FormatException]。
  static RssFeed parse(
    String raw, {
    required String feedUrl,
    String fallbackTitle = '',
  }) {
    xml.XmlDocument document;
    try {
      document = xml.XmlDocument.parse(raw);
    } on FormatException catch (error) {
      throw FormatException('RSS/Atom 解析失败：${error.message}');
    }

    final root = document.rootElement;
    final isAtom = root.name.local.toLowerCase() == 'feed';
    final channel = isAtom ? root : (_firstChild(root, 'channel') ?? root);

    final feedTitle = _firstText(channel, <String>['title']);
    final title = feedTitle.isEmpty ? fallbackTitle : feedTitle;
    final description = TextUtils.stripHtml(
      _firstText(channel, <String>['description', 'subtitle']),
    );
    var channelLink = _childText(channel, 'link');
    if (channelLink.isEmpty) channelLink = _linkHref(channel) ?? '';
    final link = TextUtils.fixUrl(channelLink);

    var image = '';
    final imageElement = _firstChild(channel, 'image');
    if (imageElement != null) {
      image = TextUtils.fixUrl(_childText(imageElement, 'url'));
    }
    if (image.isEmpty) {
      image = TextUtils.fixUrl(
        _attribute(channel, 'image', 'href') ??
            _firstText(channel, <String>['logo', 'icon']),
      );
    }

    final episodeElements = isAtom
        ? _children(channel, 'entry')
        : _children(channel, 'item');
    final episodes = episodeElements.map((xml.XmlElement item) {
      final enclosure = _firstChild(item, 'enclosure');
      var enclosureUrl = enclosure == null
          ? ''
          : TextUtils.fixUrl(_attributeOf(enclosure, 'url') ?? '');
      var episodeLink = TextUtils.fixUrl(_childText(item, 'link'));
      if (enclosureUrl.isEmpty || episodeLink.isEmpty) {
        String? enclosureHref;
        String? alternateHref;
        for (final linkElement in _children(item, 'link')) {
          final href = _attributeOf(linkElement, 'href') ?? '';
          if (href.isEmpty) continue;
          final rel = (_attributeOf(linkElement, 'rel') ?? '').toLowerCase();
          if (rel == 'enclosure') {
            enclosureHref ??= href;
          } else if (rel.isEmpty || rel == 'alternate') {
            alternateHref ??= href;
          }
        }
        if (enclosureUrl.isEmpty && enclosureHref != null) {
          enclosureUrl = TextUtils.fixUrl(enclosureHref);
        }
        if (episodeLink.isEmpty && alternateHref != null) {
          episodeLink = TextUtils.fixUrl(alternateHref);
        }
      }
      final guid = _firstText(item, <String>['guid', 'id']);
      final rawDuration = _childText(item, 'duration');
      final duration = rawDuration.isEmpty
          ? ''
          : TextUtils.parseDuration(rawDuration);
      return RssEpisode(
        id: guid.isNotEmpty
            ? guid
            : (enclosureUrl.isNotEmpty ? enclosureUrl : episodeLink),
        title: TextUtils.stripHtml(_childText(item, 'title')),
        link: episodeLink,
        enclosure: enclosureUrl,
        description: TextUtils.stripHtml(
          _firstText(item, <String>['description', 'summary', 'content']),
        ),
        duration: duration,
        pubDate: _firstText(item, <String>['pubDate', 'published', 'updated']),
      );
    }).toList();

    return RssFeed(
      title: TextUtils.stripHtml(title),
      description: description,
      link: link,
      image: TextUtils.fixUrl(image),
      feedUrl: feedUrl,
      episodes: episodes,
    );
  }

  static xml.XmlElement? _child(xml.XmlElement parent, String localName) {
    for (final node in parent.childElements) {
      if (node.name.local == localName) return node;
    }
    return null;
  }

  static xml.XmlElement? _firstChild(xml.XmlElement parent, String localName) =>
      _child(parent, localName);

  static List<xml.XmlElement> _children(
    xml.XmlElement parent,
    String localName,
  ) {
    return parent.childElements
        .where((xml.XmlElement node) => node.name.local == localName)
        .toList();
  }

  static String _childText(xml.XmlElement parent, String localName) {
    final node = _child(parent, localName);
    return node?.innerText.trim() ?? '';
  }

  static String _firstText(xml.XmlElement parent, List<String> localNames) {
    for (final localName in localNames) {
      final value = _childText(parent, localName);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  /// 读取 feed/entry 上 `<link href="...">` 形式的链接，优先 rel=alternate。
  static String? _linkHref(xml.XmlElement parent) {
    String? fallback;
    for (final link in _children(parent, 'link')) {
      final href = _attributeOf(link, 'href') ?? '';
      if (href.isEmpty) continue;
      final rel = (_attributeOf(link, 'rel') ?? '').toLowerCase();
      if (rel.isEmpty || rel == 'alternate') return href;
      fallback ??= href;
    }
    return fallback;
  }

  static String? _attributeOf(xml.XmlElement node, String localName) {
    for (final attribute in node.attributes) {
      if (attribute.name.local == localName) return attribute.value;
    }
    return null;
  }

  static String? _attribute(
    xml.XmlElement parent,
    String elementName,
    String attributeName,
  ) {
    final node = _child(parent, elementName);
    if (node == null) return null;
    return _attributeOf(node, attributeName);
  }
}
