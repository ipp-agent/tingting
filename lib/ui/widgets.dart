import 'package:flutter/material.dart';

import '../models.dart';

class CoverImage extends StatelessWidget {
  const CoverImage({
    Key? key,
    required this.url,
    this.width = 56,
    this.height = 72,
    this.radius = 6,
  }) : super(key: key);

  final String url;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Colors.teal.shade50,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Icon(
          Icons.headphones,
          color: Colors.teal.shade300,
          size: width * 0.45,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        url,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
          return Container(
            width: width,
            height: height,
            color: Colors.grey.shade200,
            child: Icon(Icons.audiotrack, color: Colors.grey.shade500),
          );
        },
      ),
    );
  }
}

class BookTile extends StatelessWidget {
  const BookTile({
    Key? key,
    required this.book,
    required this.onTap,
    this.subtitle,
    this.trailing,
  }) : super(key: key);

  final Book book;
  final VoidCallback onTap;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final info = subtitle ??
        <String>[
          if (book.author.isNotEmpty) book.author,
          if (book.chapters.isNotEmpty) '${book.chapters.length} 集',
          book.category,
        ].where((String s) => s.isNotEmpty).join(' · ');
    return ListTile(
      onTap: onTap,
      leading: CoverImage(url: book.coverUrl),
      title: Text(
        book.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        info,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({Key? key, required this.message, this.icon = Icons.inbox})
      : super(key: key);

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({Key? key, this.message = '正在加载…'}) : super(key: key);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(message),
        ],
      ),
    );
  }
}
