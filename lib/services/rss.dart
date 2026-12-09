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
  static RssFeed parse(
    String raw, {
    required String feedUrl,
    String fallbackTitle = '',
  }) {
    final document = xml.XmlDocument.parse(raw);
    final root = document.rootElement;
    final channel = _firstChild(root, 'channel') ?? root;

    final title = _childText(channel, 'title').isEmpty
        ? fallbackTitle
        : _childText(channel, 'title');
    final description = TextUtils.stripHtml(_childText(channel, 'description'));
    final link = TextUtils.fixUrl(_childText(channel, 'link'));

    var image = '';
    final imageElement = _firstChild(channel, 'image');
    if (imageElement != null) {
      image = TextUtils.fixUrl(_childText(imageElement, 'url'));
    }
    if (image.isEmpty) {
      image = _attribute(channel, 'image', 'href') ?? '';
    }

    final episodes = _children(channel, 'item').map((xml.XmlElement item) {
      final enclosure = _child(item, 'enclosure');
      final enclosureUrl = enclosure == null
          ? ''
          : TextUtils.fixUrl(_attributeOf(enclosure, 'url') ?? '');
      final guid = _childText(item, 'guid');
      final episodeLink = TextUtils.fixUrl(_childText(item, 'link'));
      final rawDuration = _childText(item, 'duration');
      final duration = rawDuration.isEmpty
          ? ''
          : TextUtils.parseDuration(rawDuration).toString();
      return RssEpisode(
        id: guid.isNotEmpty
            ? guid
            : (enclosureUrl.isNotEmpty ? enclosureUrl : episodeLink),
        title: TextUtils.stripHtml(_childText(item, 'title')),
        link: episodeLink,
        enclosure: enclosureUrl,
        description: TextUtils.stripHtml(_childText(item, 'description')),
        duration: duration,
        pubDate: _childText(item, 'pubDate'),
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
    return node?.text.trim() ?? '';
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
