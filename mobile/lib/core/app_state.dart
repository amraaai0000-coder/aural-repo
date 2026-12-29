import '../repositories/catalog_repository.dart';
import '../services/audio_recorder_service.dart';
import '../services/history_service.dart';
import '../services/live_stt_service.dart';
import '../services/practice_service.dart';
import '../services/progress_service.dart';
import '../services/roleplay_service.dart';
import '../services/stt_service.dart';
import '../services/tts_player.dart';
import '../services/tts_player_service.dart';
import '../services/voice_catalog_service.dart';
import '../viewmodels/practice_viewmodel.dart';
import '../viewmodels/roleplay_viewmodel.dart';
import '../viewmodels/settings_viewmodel.dart';
import '../models/role_model.dart';
import 'api_client.dart';
import 'app_config.dart';
import 'secure_storage.dart';
import 'constants.dart';

/// App wide services, created once.
class AppServices {
  AppServices({required this.api});

  final ApiClient api;

  late final PracticeService practice = PracticeService(api);
  late final RoleplayService roleplay = RoleplayService(api);
  late final HistoryService history = HistoryService(api);
  late final ProgressService progress = ProgressService(api);
  late final SttService stt = RestSttService(api);
  late final CatalogRepository catalog =
      CatalogRepository(VoiceCatalogService(api), roleplay);

  late final LiveSttService liveStt = WebSocketSttService(
    baseUrl: AppConfig.wsBaseUrl,
    token: SecureStorage().readAccessToken,
  );

  TtsPlayer createTtsPlayer() => TtsPlayerService(api);

  String _native(SettingsViewModel s) => s.nativeLang.isEmpty
      ? AppConstants.defaultNativeLang
      : s.nativeLang;

  String _target(SettingsViewModel s) => s.targetLang.isEmpty
      ? AppConstants.defaultTargetLang
      : s.targetLang;

  PracticeViewModel createPracticeViewModel(SettingsViewModel settings) =>
      PracticeViewModel(
        service: practice,
        capture: AudioRecorderService(),
        stt: stt,
        liveStt: liveStt,
        tts: createTtsPlayer(),
        nativeLang: () => _native(settings),
        targetLang: () => _target(settings),
      );

  RoleplayViewModel createRoleplayViewModel(
    RoleModel role,
    SettingsViewModel settings,
  ) =>
      RoleplayViewModel(
        role: role,
        service: roleplay,
        capture: AudioRecorderService(),
        stt: stt,
        liveStt: liveStt,
        tts: createTtsPlayer(),
        nativeLang: () => _native(settings),
        targetLang: () => _target(settings),
      );
}
