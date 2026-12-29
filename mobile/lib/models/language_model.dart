class LanguageModel {
  const LanguageModel({
    required this.code,
    required this.name,
  });

  final String code;
  final String name;

  factory LanguageModel.fromJson(Map<String, dynamic> json) {
    return LanguageModel(
      code: (json['code'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'code': code,
      'name': name,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LanguageModel && other.code == code && other.name == name;
  }

  @override
  int get hashCode => Object.hash(code, name);

  @override
  String toString() => '$name ($code)';
}

class LanguagePair {
  const LanguagePair({
    required this.native,
    required this.target,
  });

  final LanguageModel native;
  final LanguageModel target;

  String get nativeLang => native.code;
  String get targetLang => target.code;
  String get label => '${native.name} -> ${target.name}';
  String get key => '${native.code}->${target.code}';

  static List<LanguagePair> buildDirectionalPairs(
    List<LanguageModel> languages,
  ) {
    final unique = <LanguageModel>[];
    final seenCodes = <String>{};
    for (final language in languages) {
      final code = language.code.trim();
      final name = language.name.trim();
      if (code.isEmpty || name.isEmpty || !seenCodes.add(code)) {
        continue;
      }
      unique.add(LanguageModel(code: code, name: name));
    }

    final pairs = <LanguagePair>[];
    for (final native in unique) {
      for (final target in unique) {
        if (native.code == target.code) {
          continue;
        }
        pairs.add(LanguagePair(native: native, target: target));
      }
    }
    return List.unmodifiable(pairs);
  }

  static List<LanguagePair> filterPairs({
    required List<LanguagePair> pairs,
    String query = '',
    String? nativeFilterCode,
  }) {
    final normalizedNative = nativeFilterCode?.trim();
    final filterByNative = normalizedNative != null &&
        normalizedNative.isNotEmpty &&
        normalizedNative.toLowerCase() != 'all';
    final normalizedQuery = query.trim().toLowerCase().replaceAll('→', '->');

    return pairs.where((pair) {
      if (filterByNative && pair.native.code != normalizedNative) {
        return false;
      }
      if (normalizedQuery.isEmpty) {
        return true;
      }
      if (normalizedQuery.contains('->')) {
        final compactQuery =
            normalizedQuery.replaceAll(RegExp(r'\s*->\s*'), ' -> ');
        return pair.label.toLowerCase().contains(compactQuery);
      }
      final haystack =
          '${pair.native.name} ${pair.target.name} ${pair.native.code} ${pair.target.code}'
              .toLowerCase();
      return normalizedQuery
          .split(RegExp(r'\s+'))
          .where((token) => token.isNotEmpty)
          .every(haystack.contains);
    }).toList();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LanguagePair &&
        other.native.code == native.code &&
        other.target.code == target.code;
  }

  @override
  int get hashCode => Object.hash(native.code, target.code);

  @override
  String toString() => label;
}
