import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/sdk/wy_session_check.dart';
import 'package:cy_shine_music/core/storage/wy_cookie_store.dart';

class _MemoryStore extends WyCookieStore {
  _MemoryStore(this.cookie) : super(const FlutterSecureStorage());

  WyCookie? cookie;
  int saves = 0;

  @override
  Future<WyCookie?> load() async => cookie;

  @override
  Future<void> save(WyCookie next) async {
    saves++;
    cookie = next;
  }

  @override
  Future<void> clear() async {
    cookie = null;
  }
}

ProviderContainer _container(
  _MemoryStore store, {
  required WySessionVerifier verifier,
}) {
  final container = ProviderContainer(
    overrides: [
      wyCookieStoreProvider.overrideWithValue(store),
      wySessionVerifierProvider.overrideWithValue(verifier),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('WyCookie.mergedWith', () {
    const cookie = WyCookie(raw: 'MUSIC_U=old; __csrf=csrf-1');

    test('adds cookies the server sends back', () {
      final merged = cookie.mergedWith([
        'NMTID=nm-1; Path=/; Expires=Wed, 01 Jan 2031 00:00:00 GMT',
      ]);
      expect(merged.raw, contains('NMTID=nm-1'));
      expect(merged.raw, contains('MUSIC_U=old'));
      expect(merged.musicU, 'old');
    });

    test('replaces an existing cookie value in place', () {
      final merged = cookie.mergedWith(['MUSIC_U=fresh; Path=/']);
      expect(merged.musicU, 'fresh');
      expect(merged.raw, contains('__csrf=csrf-1'));
      // The old spelling is kept, which matters: NetEase is case-sensitive.
      expect(merged.raw, startsWith('MUSIC_U=fresh'));
    });

    test('removes a cookie cleared with deleted', () {
      final merged = cookie.mergedWith(['__csrf=deleted']);
      expect(merged.raw, 'MUSIC_U=old');
    });

    test('returns the same object when nothing actually changed', () {
      expect(identical(cookie.mergedWith(['MUSIC_U=old']), cookie), isTrue);
    });

    test('drops MUSIC_U when the server clears it', () {
      final merged = cookie.mergedWith(['MUSIC_U=deleted']);
      expect(merged.isLoggedIn, isFalse);
    });
  });

  group('session check', () {
    test('a dead session is reported and the verdict sticks', () async {
      final store = _MemoryStore(const WyCookie(raw: 'MUSIC_U=stale'));
      var calls = 0;
      final container = _container(
        store,
        verifier: (cookie) async {
          calls++;
          return WySessionCheckResult(valid: false, cookie: cookie);
        },
      );
      await container.read(wyCookieProvider.future);

      final expired = await container
          .read(wyCookieProvider.notifier)
          .verifySession();

      expect(expired, isTrue);
      expect(calls, 1);
      expect(
        container.read(wySessionValidityProvider),
        WySessionValidity.expired,
      );
      // The cookie is kept: the user may still want to retry before scanning.
      expect(store.cookie?.raw, 'MUSIC_U=stale');
    });

    test(
      'refreshed cookies are written back, which extends the session',
      () async {
        final store = _MemoryStore(const WyCookie(raw: 'MUSIC_U=old'));
        final container = _container(
          store,
          verifier: (cookie) async => WySessionCheckResult(
            valid: true,
            cookie: cookie.mergedWith(['MUSIC_U=new']).copyWith(nickname: '小栖'),
          ),
        );
        await container.read(wyCookieProvider.future);

        final expired = await container
            .read(wyCookieProvider.notifier)
            .verifySession();

        expect(expired, isFalse);
        expect(store.cookie?.musicU, 'new');
        expect(store.cookie?.nickname, '小栖');
        expect(store.saves, 1);
        expect(
          container.read(wySessionValidityProvider),
          WySessionValidity.valid,
        );
      },
    );

    test('a network failure never accuses the session', () async {
      final store = _MemoryStore(const WyCookie(raw: 'MUSIC_U=abc'));
      final container = _container(store, verifier: (cookie) async => null);
      await container.read(wyCookieProvider.future);

      final expired = await container
          .read(wyCookieProvider.notifier)
          .verifySession();

      expect(expired, isFalse);
      expect(
        container.read(wySessionValidityProvider),
        WySessionValidity.unknown,
      );
      expect(store.saves, 0);
    });

    test('checks are throttled unless forced', () async {
      final store = _MemoryStore(const WyCookie(raw: 'MUSIC_U=abc'));
      var calls = 0;
      final container = _container(
        store,
        verifier: (cookie) async {
          calls++;
          return WySessionCheckResult(valid: true, cookie: cookie);
        },
      );
      await container.read(wyCookieProvider.future);
      final notifier = container.read(wyCookieProvider.notifier);

      await notifier.verifySession();
      await notifier.verifySession();
      expect(calls, 1);

      await notifier.verifySession(force: true);
      expect(calls, 2);
    });

    test('signing out clears the verdict', () async {
      final store = _MemoryStore(const WyCookie(raw: 'MUSIC_U=abc'));
      final container = _container(
        store,
        verifier: (cookie) async =>
            WySessionCheckResult(valid: false, cookie: cookie),
      );
      await container.read(wyCookieProvider.future);
      final notifier = container.read(wyCookieProvider.notifier);
      await notifier.verifySession();
      expect(
        container.read(wySessionValidityProvider),
        WySessionValidity.expired,
      );

      await notifier.clear();
      expect(
        container.read(wySessionValidityProvider),
        WySessionValidity.unknown,
      );
      expect(store.cookie, isNull);
    });

    test('no cookie means nothing to check', () async {
      final store = _MemoryStore(null);
      var calls = 0;
      final container = _container(
        store,
        verifier: (cookie) async {
          calls++;
          return WySessionCheckResult(valid: true, cookie: cookie);
        },
      );
      await container.read(wyCookieProvider.future);

      expect(
        await container.read(wyCookieProvider.notifier).verifySession(),
        isFalse,
      );
      expect(calls, 0);
    });
  });
}
