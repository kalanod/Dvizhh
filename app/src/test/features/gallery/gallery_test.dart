import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:dvizzh_app/core/media/save_photo.dart';
import 'package:dvizzh_app/core/network/api_client.dart';
import 'package:dvizzh_app/core/network/api_providers.dart';
import 'package:dvizzh_app/features/auth/domain/account.dart';
import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/gallery/presentation/gallery_controller.dart';
import 'package:dvizzh_app/features/gallery/presentation/gallery_image.dart';
import 'package:dvizzh_app/features/gallery/presentation/gallery_preview.dart';
import 'package:dvizzh_app/features/gallery/presentation/gallery_screen.dart';
import 'package:dvizzh_app/features/gallery/presentation/gallery_upload.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final bytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _Session extends Session {
  @override
  Future<Account?> build() async => null;
}

class _Api extends Fake implements ApiClient {
  final ids = List.generate(55, (i) => '$i');
  final offsets = <int>[];
  final downloads = <String>[];
  Completer<void>? wait;
  int? failure;
  bool canUpload = true;

  Json photo(String id) => {
    'id': id,
    'content_url': '/api/media/$id/content',
    'created_at': '2027-01-03T11:00:00Z',
    'width': 400,
    'height': 300,
    'can_delete': id != '1',
  };

  @override
  Future<Uint8List> media(String url, {CancelToken? cancelToken}) async {
    downloads.add(url);
    return bytes;
  }

  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Json? query,
    Object? body,
    Json? headers,
    String? contentType,
    bool authenticated = true,
  }) async {
    expect(authenticated, isTrue);
    if (path == '/media/config') return <String, dynamic>{'max_bytes': 100000};
    if (method == 'DELETE') {
      expect(path, '/events/id/gallery/0');
      ids.remove('0');
      return null;
    }
    expect(path, '/events/id/gallery');
    if (method == 'POST') {
      expect(contentType, 'application/octet-stream');
      expect(body, bytes);
      ids.insert(0, 'new');
      return photo('new');
    }
    final offset = query!['offset'] as int;
    final limit = query['limit'] as int;
    offsets.add(offset);
    final items = ids.skip(offset).take(limit).map(photo).toList();
    await wait?.future;
    if (failure case final status?) throw ApiFailure('Ошибка', status: status);
    return <String, dynamic>{
      'can_upload': canUpload,
      'has_more': offset + items.length < ids.length,
      'total': ids.length,
      'items': items,
    };
  }
}

void main() {
  late _Api api;
  late ProviderContainer container;
  String? saved;
  final provider = galleryProvider('id');
  setUp(() {
    api = _Api();
    container = ProviderContainer.test(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        sessionProvider.overrideWith(_Session.new),
        savePhotoProvider.overrideWithValue((data, id) async {
          expect(data, bytes);
          saved = id;
        }),
        pickGalleryImageProvider.overrideWithValue(
          () async => (name: 'file.png', bytes: bytes),
        ),
      ],
    );
  });

  test('Pagination ignores stale reads, deduplicates overlaps and handles revoked access', () async {
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    final notifier = container.read(provider.notifier);
    api.wait = Completer();
    final pending = notifier.loadMore();
    await notifier.loadMore();
    expect(api.offsets, [0, 24]);
    await notifier.upload(bytes);
    api.wait!.complete();
    await pending;
    expect(container.read(provider).requireValue.page.items.length, 25);
    api.ids.insert(0, 'external');
    api.failure = 500;
    await notifier.loadMore();
    expect(container.read(provider).requireValue.nextError, isA<ApiFailure>());
    api.failure = null;
    await notifier.loadMore();
    final feed = container.read(provider).requireValue;
    expect(feed.offset, 49);
    expect(feed.page.items.length, 48);
    api.failure = 403;
    await notifier.loadMore();
    expect(container.read(provider).hasError, isTrue);
    expect(container.read(provider).asData, isNull);
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Full width preview, viewer swipe, permissions, save, delete and upload',
    (tester) async {
      await pump(
        tester,
        const Scaffold(
          body: SingleChildScrollView(child: GalleryPreview(eventId: 'id')),
        ),
      );
      expect(find.text('+52'), findsOneWidget);
      expect(api.downloads.length, 3);
      expect(tester.getSize(find.byType(GalleryImage).first).width, 800);
      await tester.tap(find.byType(GalleryImage).first);
      await tester.pumpAndSettle();
      expect(find.text('1 из 55'), findsOneWidget);
      await tester.tap(find.byTooltip('Сохранить на устройство'));
      await tester.pumpAndSettle();
      expect(saved, '0');
      expect(find.text('Фото сохранено на устройстве'), findsOneWidget);
      await tester.drag(find.byType(PageView), const Offset(-650, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 из 55'), findsOneWidget);
      expect(find.byTooltip('Удалить фото'), findsNothing);
      await tester.drag(find.byType(PageView), const Offset(650, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Удалить фото'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(find.text('1 из 54'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('+51'), findsOneWidget);
      await tester.tap(find.byTooltip('Добавить фото'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<GalleryImage>(find.byType(GalleryImage).first).photo.id,
        'new',
      );
      expect(find.text('+52'), findsOneWidget);
    },
  );

  testWidgets('Grid requests subsequent pages only near the end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api.canUpload = false;
    await pump(tester, const GalleryScreen(eventId: 'id'));
    expect(api.offsets, [0]);
    expect(find.byTooltip('Добавить фото'), findsNothing);
    for (var i = 0; i < 7; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -460));
      await tester.pumpAndSettle();
    }
    expect(api.offsets, [0, 24, 48]);
    expect(container.read(provider).requireValue.page.items.length, 55);
  });
  testWidgets(
    'Overlay opens the complete gallery without refetching page one',
    (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(child: GalleryPreview(eventId: 'id')),
            ),
          ),
          GoRoute(
            path: '/events/:id/gallery',
            name: 'eventGallery',
            builder: (_, state) =>
                GalleryScreen(eventId: state.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('+52'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+52'));
      await tester.pumpAndSettle();
      expect(find.byType(GalleryScreen), findsOneWidget);
      expect(api.offsets.where((offset) => offset == 0), hasLength(1));
    },
  );
}
