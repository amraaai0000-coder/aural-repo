class RoleModel {
  const RoleModel({
    required this.id,
    required this.title,
    required this.defaultVoiceId,
    required this.voiceIds,
  });

  final String id;
  final String title;
  final String defaultVoiceId;
  final List<String> voiceIds;

  int get totalVoices => voiceIds.length;

  int get extraVoiceCount => voiceIds.length > 1 ? voiceIds.length - 1 : 0;

  factory RoleModel.fromJson(Map<String, dynamic> json) {
    final defaultVoice = (json['default_voice_id'] ??
            json['default_voice'] ??
            json['default_speaker'] ??
            '')
        .toString();

    final rawVoices = json['voice_ids'] ?? json['voices'];
    final parsedVoices = <String>[];
    if (rawVoices is List) {
      for (final entry in rawVoices) {
        if (entry is String && entry.trim().isNotEmpty) {
          parsedVoices.add(entry.trim());
        } else if (entry is Map<String, dynamic>) {
          final id = entry['id'];
          if (id is String && id.trim().isNotEmpty) {
            parsedVoices.add(id.trim());
          }
        }
      }
    }

    if (parsedVoices.isEmpty && defaultVoice.isNotEmpty) {
      parsedVoices.add(defaultVoice);
    } else if (defaultVoice.isNotEmpty && !parsedVoices.contains(defaultVoice)) {
      parsedVoices.insert(0, defaultVoice);
    }

    return RoleModel(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? json['name'] ?? '').toString(),
      defaultVoiceId:
          defaultVoice.isNotEmpty ? defaultVoice : (parsedVoices.firstOrNull ?? ''),
      voiceIds: List.unmodifiable(parsedVoices),
    );
  }
}
