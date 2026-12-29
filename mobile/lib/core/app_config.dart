class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  /// Streaming speech to text relay (plain ws:// for testing only).
  static const String wsBaseUrl = String.fromEnvironment(
    'WS_BASE_URL',
    defaultValue: 'wss://aural.52.66.252.24.sslip.io',
  );

  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  static const String defaultPracticeVoiceId = 'shubh_hi_ads';
  static const String defaultPracticeVoiceName = 'Shubh';

  static const String defaultNativeLang = 'hi-IN';
  static const String defaultTargetLang = 'en-IN';
  static const String defaultNativeLabel = 'Hindi';
  static const String defaultTargetLabel = 'English';

  static const int audioSampleRateHz = 16000;
  static const int audioNumChannels = 1;
  static const int audioBitsPerSample = 16;
  static const int silenceEndMs = 500;

  static String get normalizedApiBaseUrl {
    final trimmed = apiBaseUrl.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static String? resolveMediaUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) {
      return null;
    }
    final value = rawUrl.trim();
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    final path = value.startsWith('/') ? value : '/$value';
    return '$normalizedApiBaseUrl$path';
  }
}
