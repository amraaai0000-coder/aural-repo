import 'dart:convert';

import 'package:aural/core/api_client.dart';
import 'package:aural/core/secure_storage.dart';
import 'package:aural/services/history_service.dart';
import 'package:aural/viewmodels/history_viewmodel.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auth token is saved, read and cleared', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final storage = SecureStorage();
    await storage.saveToken('abc');
    expect(await storage.getToken(), 'abc');
    await storage.clearToken();
    expect(await storage.getToken(), isNull);
  });

  test('rename shows the server title and delete removes the session', () async {
    FlutterSecureStorage.setMockInitialValues({'aural_access_token': 't'});
    var deleted = false;
    var renameStatus = 200;
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer t');
      if (request.method == 'PATCH') {
        expect(request.url.path, '/api/history/sessions/s1');
        expect(jsonDecode(request.body), {'title': 'B'});
        return renameStatus == 200
            ? http.Response('{"id":"s1","title":"Saved B"}', 200)
            : http.Response('{"detail":"session not found"}', renameStatus);
      }
      if (request.method == 'DELETE') {
        expect(request.url.path, '/api/history/sessions/s1');
        deleted = true;
        return http.Response('{"deleted":"s1"}', 200);
      }
      return http.Response(
        deleted ? '{"sessions":[]}' : '{"sessions":[{"id":"s1","title":"A"}]}',
        200,
      );
    });
    final api = ApiClient(
      secureStorage: SecureStorage(),
      httpClient: client,
      baseUrl: 'https://example.com',
    );
    final vm = HistoryViewModel(HistoryService(api));

    await vm.load();
    expect(await vm.rename('s1', ' B '), isTrue);
    expect(vm.visible.single.title, 'Saved B');

    renameStatus = 404;
    expect(await vm.rename('s1', 'B'), isFalse);
    expect(vm.visible.single.title, 'Saved B');
    expect(vm.error, 'session not found');

    expect(await vm.delete('s1'), isTrue);
    expect(deleted, isTrue);
    expect(vm.visible, isEmpty);
  });
}
