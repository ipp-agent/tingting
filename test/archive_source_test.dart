import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tingshu_app/models.dart';
import 'package:tingshu_app/services/http_client.dart';
import 'package:tingshu_app/sources/archive_source.dart';

ArchiveSource _source(Future<http.Response> Function(http.Request) handler) {
  return ArchiveSource(httpClient: AppHttpClient(client: MockClient(handler)));
}

void main() {
  test('搜索解析 advancedsearch 的 docs', () async {
    final ArchiveSource source = _source((http.Request request) async {
      expect(request.url.host, 'archive.org');
      return http.Response(
        jsonEncode(<String, dynamic>{
          'response': <String, dynamic>{
            'docs': <dynamic>[
              <String, dynamic>{
                'identifier': 'pride_librivox',
                'title': <String>['Pride and Prejudice'],
                'creator': 'Jane Austen',
                'description': '<b>Classic</b> novel.',
              },
            ],
          },
        }),
        200,
      );
    });

    final List<Book> books = await source.search('pride');
    expect(books, hasLength(1));
    expect(books.first.title, 'Pride and Prejudice');
    expect(books.first.author, 'Jane Austen');
    expect(books.first.description, 'Classic novel.');
    expect(
      books.first.coverUrl,
      'https://archive.org/services/img/pride_librivox',
    );
  });

  test('详情从 metadata 挑 MP3 生成章节', () async {
    final ArchiveSource source = _source((http.Request request) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'metadata': <String, dynamic>{'title': 'Sense and Sensibility'},
          'files': <dynamic>[
            <String, String>{
              'name': '01.mp3',
              'format': 'VBR MP3',
              'length': '2700.5',
            },
            <String, String>{
              'name': '01_64kb.mp3',
              'format': '64Kbps MP3',
              'length': '2700',
            },
            <String, String>{'name': '01.ogg', 'format': 'Ogg Vorbis'},
            <String, String>{'name': 'cover.jpg', 'format': 'JPEG'},
          ],
        }),
        200,
      );
    });

    final Book book = Book.create(sourceId: 'archive', rawId: 'x', title: 'X');
    final Book detail = await source.detail(book);
    expect(detail.title, 'Sense and Sensibility');
    expect(detail.chapters, hasLength(1));
    expect(detail.chapters.first.url, contains('/download/x/01.mp3'));
    expect(detail.chapters.first.duration, const Duration(seconds: 2701));
  });

  test('mm:ss 形式的时长也能解析', () async {
    final ArchiveSource source = _source((http.Request request) async {
      return http.Response(
        jsonEncode(<String, dynamic>{
          'metadata': <String, dynamic>{},
          'files': <dynamic>[
            <String, String>{
              'name': 'a.mp3',
              'format': 'VBR MP3',
              'length': '45:38',
            },
          ],
        }),
        200,
      );
    });

    final Book detail = await source.detail(
      Book.create(sourceId: 'archive', rawId: 'x', title: 'X'),
    );
    expect(
      detail.chapters.first.duration,
      const Duration(minutes: 45, seconds: 38),
    );
    expect(detail.chapters.first.title, 'a');
  });
}
