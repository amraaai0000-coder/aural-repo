import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String path) => File(path).readAsStringSync();

  Iterable<File> dartFiles(String dir) => Directory(dir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  test('orb state names are never shown as labels', () {
    final label = RegExp('[\'"](Listening|Thinking|Speaking)[.…]*[\'"]');
    for (final dir in ['lib/views', 'lib/widgets']) {
      for (final file in dartFiles(dir)) {
        expect(label.hasMatch(file.readAsStringSync()), isFalse,
            reason: file.path);
      }
    }
  });

  test('no divider above the session controls', () {
    expect(
      read('lib/widgets/session_control_bar.dart').contains('Divider('),
      isFalse,
    );
  });

  test('roleplay list is one column with no mic in the pills', () {
    final list = read('lib/views/roleplay/roleplay_list_screen.dart');
    expect(list.contains('GridView'), isFalse);
    expect(list.contains('Icons.mic'), isFalse);
  });
}
