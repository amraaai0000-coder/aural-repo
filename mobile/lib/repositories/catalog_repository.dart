import '../core/api_client.dart';
import '../core/constants.dart';
import '../models/role_model.dart';
import '../models/voice_model.dart';
import '../services/roleplay_service.dart';
import '../services/voice_catalog_service.dart';

/// Roles and voices from the API, with the bundled snapshot as fallback.
class CatalogRepository {
  CatalogRepository(this._voiceService, this._roleService);

  final VoiceCatalogService _voiceService;
  final RoleplayService _roleService;

  final Map<String?, List<VoiceModel>> _voices = {};
  List<RoleModel>? _roles;

  Future<List<VoiceModel>> voices({String? mode}) async {
    final cached = _voices[mode];
    if (cached != null) return cached;
    try {
      final fetched = await _voiceService.fetchVoices(mode: mode);
      if (fetched.isNotEmpty) return _voices[mode] = fetched;
    } on ApiException {
      // Not cached, so the next call tries the server again.
    }
    return _fallback(mode);
  }

  List<VoiceModel> _fallback(String? mode) {
    if (mode == null) return AppConstants.fallbackVoices;
    int rank(VoiceModel v) =>
        (mode == 'practice' ? v.rankPractice : v.rankRoleplay) ?? 0;
    return AppConstants.fallbackVoices
        .where((v) => v.modes.contains(mode))
        .toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Future<String> previewUrl(String voiceId) =>
      _voiceService.previewUrl(voiceId);

  Future<List<RoleModel>> roles() async {
    if (_roles != null) return _roles!;
    try {
      final fetched = await _roleService.fetchRoles();
      if (fetched.isNotEmpty) return _roles = fetched;
    } on ApiException {
      // Same as above.
    }
    return AppConstants.fallbackRoles;
  }

  String voiceName(String id) {
    for (final list in [..._voices.values, AppConstants.fallbackVoices]) {
      for (final voice in list) {
        if (voice.id == id) return voice.displayName;
      }
    }
    return voiceDisplayNameFromId(id);
  }
}

/// "sanchita +2 voices", "ritu +1 voice".
String roleVoiceLabel(RoleModel role) {
  final name = role.defaultVoiceId.split('_').first.toLowerCase();
  final extra = role.extraVoiceCount;
  if (extra == 0) return name;
  return '$name +$extra ${extra == 1 ? 'voice' : 'voices'}';
}
