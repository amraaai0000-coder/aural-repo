class UserModel {
  const UserModel({
    required this.id,
    required this.email,
    required this.provider,
    this.avatarUrl,
    this.hasPassword = false,
    this.nativeLang,
    this.targetLang,
    this.themeMode = 'dark',
    this.fontStyle = 'noto_serif',
    this.createdAt,
    this.levels,
  });

  final String id;
  final String email;
  final String provider;
  final String? avatarUrl;
  final bool hasPassword;
  final String? nativeLang;
  final String? targetLang;
  final String themeMode;
  final String fontStyle;
  final DateTime? createdAt;

  /// Level per target language. Null when the backend does not send levels.
  final Map<String, String>? levels;

  /// Only a new account: the server fills in a level for every older one.
  bool get needsLevel =>
      targetLang != null && levels != null && !levels!.containsKey(targetLang);

  bool get hasSelectedLanguages => nativeLang != null && targetLang != null;

  String get providerLabel {
    if (provider.toLowerCase().contains('google')) {
      return 'Google login';
    }
    return 'Email login';
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created_at'];
    return UserModel(
      id: (json['id'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      provider: (json['provider'] ?? 'email').toString(),
      avatarUrl: _readOptionalString(json['avatar_url']),
      hasPassword: json['has_password'] == true,
      nativeLang: _readOptionalString(json['native_lang']),
      targetLang: _readOptionalString(json['target_lang']),
      themeMode: _readThemeMode(json['theme_mode']),
      fontStyle: json['font_style'] == 'system' ? 'system' : 'noto_serif',
      createdAt: createdRaw is String ? DateTime.tryParse(createdRaw) : null,
      levels: json['levels'] is Map
          ? (json['levels'] as Map).map((k, v) => MapEntry('$k', '$v'))
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'provider': provider,
      'avatar_url': avatarUrl,
      'has_password': hasPassword,
      'native_lang': nativeLang,
      'target_lang': targetLang,
      'theme_mode': themeMode,
      'font_style': fontStyle,
      'created_at': createdAt?.toIso8601String(),
      if (levels != null) 'levels': levels,
    };
  }

  UserModel copyWith({
    String? id,
    String? email,
    String? provider,
    String? avatarUrl,
    bool? hasPassword,
    String? nativeLang,
    String? targetLang,
    String? themeMode,
    String? fontStyle,
    DateTime? createdAt,
    Map<String, String>? levels,
  }) {
    return UserModel(
      id: id ?? this.id,
      email: email ?? this.email,
      provider: provider ?? this.provider,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      hasPassword: hasPassword ?? this.hasPassword,
      nativeLang: nativeLang ?? this.nativeLang,
      targetLang: targetLang ?? this.targetLang,
      themeMode: themeMode ?? this.themeMode,
      fontStyle: fontStyle ?? this.fontStyle,
      createdAt: createdAt ?? this.createdAt,
      levels: levels ?? this.levels,
    );
  }

  static String? _readOptionalString(Object? value) {
    if (value is! String) {
      return null;
    }
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _readThemeMode(Object? value) {
    if (value is String) {
      final mode = value.trim().toLowerCase();
      if (mode == 'light' || mode == 'system') return mode;
    }
    return 'dark';
  }
}
