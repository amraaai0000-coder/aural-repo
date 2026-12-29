import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/constants.dart';
import '../models/role_model.dart';
import '../models/voice_model.dart';
import '../services/tts_player.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../viewmodels/voice_session_viewmodel.dart';
import 'aural_orb.dart';

/// Opens the sheet for [session] and applies the choice on "Done".
/// [mode] is 'practice' or 'roleplay' and picks that ranked voice list.
Future<void> pickVoice(
  BuildContext context, {
  required VoiceSessionViewModel session,
  required String defaultVoiceId,
  required String mode,
  RoleModel? role,
}) async {
  final services = context.read<AppServices>();
  await session.holdCapture();
  var voices = await services.catalog.voices(mode: mode);
  if (role != null) voices = voicesForRole(role, voices);
  if (!context.mounted) return session.releaseCapture();

  final chosen = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor:
        context.palette.isDark ? AppColors.sheetDark : Colors.white,
    builder: (_) => ChooseVoiceSheet(
      voices: voices,
      selectedId: session.voiceId,
      defaultId: defaultVoiceId,
      previewUrl: services.catalog.previewUrl,
      createPlayer: services.createTtsPlayer,
    ),
  );
  if (chosen != null) session.setVoice(chosen);
  await session.releaseCapture();
}

/// The role's own voices in its order. A friend only gets their own gender.
List<VoiceModel> voicesForRole(RoleModel role, List<VoiceModel> voices) {
  final byId = {for (final voice in voices) voice.id: voice};
  final bundled = {
    for (final voice in AppConstants.fallbackVoices) voice.id: voice,
  };
  final wrong = switch (role.id) {
    'male_friend' => 'female',
    'female_friend' => 'male',
    _ => null,
  };
  return [
    for (final id in role.voiceIds)
      if ((byId[id] ?? bundled[id]) case final VoiceModel voice)
        if (wrong == null ||
            (voice.gender.isNotEmpty ? voice.gender : bundled[id]?.gender) !=
                wrong)
          voice,
  ];
}

class ChooseVoiceSheet extends StatefulWidget {
  const ChooseVoiceSheet({
    super.key,
    required this.voices,
    required this.selectedId,
    required this.defaultId,
    required this.previewUrl,
    required this.createPlayer,
  });

  final List<VoiceModel> voices;
  final String selectedId;
  final String defaultId;
  final Future<String> Function(String voiceId) previewUrl;
  final TtsPlayer Function() createPlayer;

  @override
  State<ChooseVoiceSheet> createState() => _ChooseVoiceSheetState();
}

class _ChooseVoiceSheetState extends State<ChooseVoiceSheet> {
  late final TtsPlayer _player = widget.createPlayer();
  late String _selected = widget.selectedId;
  String? _playing;
  String? _error;
  String _query = '';
  final ScrollController _scroll = ScrollController();

  static const _languageNames = {
    'en-IN': ['english'],
    'hi-IN': ['hindi', 'हिंदी', 'हिन्दी'],
    'bn-IN': ['bengali', 'bangla', 'বাংলা'],
    'gu-IN': ['gujarati', 'ગુજરાતી'],
    'kn-IN': ['kannada', 'ಕನ್ನಡ'],
    'ml-IN': ['malayalam', 'മലയാളം'],
    'mr-IN': ['marathi', 'मराठी'],
    'od-IN': ['odia', 'oriya', 'ଓଡ଼ିଆ'],
    'pa-IN': ['punjabi', 'ਪੰਜਾਬੀ'],
    'ta-IN': ['tamil', 'தமிழ்'],
    'te-IN': ['telugu', 'తెలుగు'],
  };

  /// Voices with the typed name come first (a whole name before the start of
  /// one), then the typed language, then bilingual voices, then the rest. The
  /// order inside each group does not change.
  List<VoiceModel> get _ordered {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.voices;
    final words = query.split(RegExp(r'\s+'));

    int byName(VoiceModel voice) {
      final own = voice.displayName.toLowerCase();
      if (words.contains(own)) return 0;
      return words.any((word) => own.startsWith(word)) ? 1 : 2;
    }

    int byLanguage(VoiceModel voice) {
      final names = _languageNames[voice.language] ?? const <String>[];
      if (words.any((word) => names.any((name) => name.startsWith(word)))) {
        return 0;
      }
      final label = voice.languageLabel.toLowerCase();
      return words.any((word) => label.contains(word)) ? 1 : 2;
    }

    int group(VoiceModel voice) => byName(voice) * 3 + byLanguage(voice);

    return [
      for (var g = 0; g < 9; g++)
        ...widget.voices.where((voice) => group(voice) == g),
    ];
  }

  Widget _search() {
    final p = context.palette;
    return TextField(
      key: const ValueKey('voice_language_search'),
      onChanged: (value) {
        setState(() => _query = value);
        if (_scroll.hasClients) _scroll.jumpTo(0);
      },
      textInputAction: TextInputAction.search,
      style: TextStyle(color: p.textPrimary, fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: 'Name or language',
        hintStyle: TextStyle(
          color: p.textMuted.withValues(alpha: 0.6),
          fontSize: 12,
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 6),
        suffixIcon: Icon(Icons.search, size: 18, color: p.textMuted),
        suffixIconConstraints: const BoxConstraints(minWidth: 24),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: p.borderStrong),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: p.borderStrong),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: AppColors.cyan),
        ),
      ),
    );
  }

  Future<void> _preview(String voiceId) async {
    final stop = _playing == voiceId;
    setState(() {
      _playing = stop ? null : voiceId;
      _error = null;
    });
    if (stop) return _player.stop();
    try {
      await _player.stop();
      final url = await widget.previewUrl(voiceId);
      if (!mounted || _playing != voiceId) return;
      await _player.playUrl(url);
    } catch (_) {
      if (mounted) setState(() => _error = 'Preview abhi available nahi hai');
    }
    if (mounted && _playing == voiceId) setState(() => _playing = null);
  }

  @override
  void dispose() {
    unawaited(_player.dispose());
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final voices = _ordered;
    // Keeps the list and Done button above the keyboard while searching.
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Choose Voice',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: _search()),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  controller: _scroll,
                  shrinkWrap: true,
                  itemCount: voices.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => _row(voices[i]),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style:
                        const TextStyle(color: AppColors.error, fontSize: 13),
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(_selected),
                style: FilledButton.styleFrom(
                  backgroundColor: p.actionBackground,
                  foregroundColor: p.actionForeground,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _row(VoiceModel voice) {
    final p = context.palette;
    final selected = voice.id == _selected;
    return Material(
      color: selected ? p.surfaceElevated : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? AppColors.cyan : p.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selected = voice.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          child: Row(
            children: [
              AuralOrb(size: 34, voiceId: voice.id),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            voice.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.textPrimary),
                          ),
                        ),
                        if (voice.id == widget.defaultId)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.borderStrong),
                            ),
                            child: Text(
                              'Default',
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (voice.languageLabel.isNotEmpty)
                      Text(
                        voice.languageLabel,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.textMuted, fontSize: 12),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Preview ${voice.displayName}',
                onPressed: () => _preview(voice.id),
                icon: Icon(
                  _playing == voice.id
                      ? Icons.stop_circle_outlined
                      : Icons.play_circle_outline,
                  size: 24,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
