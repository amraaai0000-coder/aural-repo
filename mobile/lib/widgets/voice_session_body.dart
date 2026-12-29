import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../models/voice_session_state.dart';
import '../services/tts_player.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../viewmodels/voice_session_viewmodel.dart';
import 'aural_orb.dart';
import 'live_turn.dart';
import 'option_list.dart';
import 'session_control_bar.dart';
import 'transcript_overlay.dart';

/// Orb, live text and controls, shared by Practice and Roleplay.
class VoiceSessionBody extends StatefulWidget {
  const VoiceSessionBody({
    super.key,
    required this.viewModel,
    required this.onPickVoice,
    this.showStartLabel = false,
    this.showEndButton = false,
    this.endingLabel = 'Ending session...',
    this.onEnded,
  });

  final VoiceSessionViewModel viewModel;
  final VoidCallback onPickVoice;
  final bool showStartLabel;
  final bool showEndButton;
  final String endingLabel;

  /// Called once the session has finished ending.
  final VoidCallback? onEnded;

  @override
  State<VoiceSessionBody> createState() => _VoiceSessionBodyState();
}

class _VoiceSessionBodyState extends State<VoiceSessionBody> {
  bool _transcript = false;

  PlayState _playState(VoiceSessionViewModel vm) => switch (vm.orbState) {
        OrbState.thinking => PlayState.loading,
        OrbState.speaking => PlayState.pause,
        _ when vm.thinking => PlayState.loading,
        _ => PlayState.play,
      };

  VoidCallback? _togglePlay(
    VoiceSessionViewModel vm, {
    bool latestOnly = false,
  }) =>
      vm.orbState != OrbState.ending &&
              (vm.orbState == OrbState.speaking || vm.canReplay)
          ? () => vm.togglePlay(latestOnly: latestOnly)
          : null;

  @override
  Widget build(BuildContext context) {
    // Rebuilds when the reply's audio starts or stops; words update inside.
    final progress = widget.viewModel.speechProgress;
    final vm = widget.viewModel;
    final catalog = context.read<AppServices>().catalog;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final voice = catalog.voiceName(vm.voiceId);
        // Fixed for this child: the view that is fading out must not turn
        // into the new one when the audio position changes.
        final chat = _transcript;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: ValueListenableBuilder<SpeechProgress?>(
            key: ValueKey(chat ? 'transcript' : 'orb'),
            valueListenable: progress,
            builder: (context, heard, _) => chat
                ? TranscriptOverlay(
                    messages: vm.messages,
                    pending: vm.thinking,
                    muted: vm.muted,
                    voiceName: voice,
                    onMic: vm.toggleMic,
                    onClose: () => setState(() => _transcript = false),
                    onVoice: widget.onPickVoice,
                    onPlay: vm.playReply,
                    speaking: vm.speakingMessage,
                    voiceId: vm.voiceId,
                    playState: _playState(vm),
                    onTogglePlay: _togglePlay(vm),
                    spokenOf: (m) => revealedChars(vm, m, heard),
                  )
                : _main(context, vm, voice, heard),
          ),
        );
      },
    );
  }

  Widget _main(
    BuildContext context,
    VoiceSessionViewModel vm,
    String voice,
    SpeechProgress? heard,
  ) {
    final p = context.palette;
    final ending = vm.orbState == OrbState.ending;
    final awaitingVoice = vm.orbState == OrbState.speaking &&
        vm.reportsProgress &&
        heard == null;
    final processing = vm.orbState == OrbState.thinking || awaitingVoice;
    final hasText = !ending &&
        (vm.messages.isNotEmpty || vm.partial.isNotEmpty || vm.thinking);
    final notice = vm.micDenied
        ? 'Microphone access is off. Allow it in your phone’s app settings, '
            'then tap the mic again.'
        : vm.error;

    // Only the newest line may offer options, so a check hides the old ones.
    // A tapped option stays visible until its reply arrives.
    final question = vm.selectedOption != null
        ? vm.messages.where((m) => !m.fromUser).lastOrNull
        : vm.messages.lastOrNull;
    final options = hasText && question != null && !question.fromUser
        ? question.options
        : const <String>[];
    // They appear together, once the question has been typed out.
    final typed = options.isEmpty || vm.selectedOption != null
        ? null
        : revealedChars(vm, question!, heard);
    final showOptions =
        options.isNotEmpty && (typed == null || typed >= question!.text.length);

    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              // Four clear lines of text, with a faded line above and below.
              final line =
                  MediaQuery.textScalerOf(context).scale(16) * 1.45;
              final textHeight = math.min(line * 6, box.maxHeight * 0.5);
              final size = math.min(
                220.0,
                math.min(
                  box.maxWidth * 0.62,
                  box.maxHeight * (options.isEmpty ? 0.45 : 0.28),
                ),
              );
              return Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    height: options.isNotEmpty
                        ? box.maxHeight * 0.34
                        : (hasText
                            ? box.maxHeight - textHeight
                            : box.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Semantics(
                          button: true,
                          label: vm.active ? 'Voice orb' : 'Start session',
                          child: GestureDetector(
                            onTap: vm.tapOrb,
                            child: AuralOrb(
                              size: size,
                              voiceId: vm.voiceId,
                              // The listening motion needs a human voice.
                              state: vm.orbState == OrbState.listening &&
                                      !vm.userSpeaking
                                  ? OrbState.idle
                                  : vm.orbState,
                              level: vm.level,
                              label: widget.showStartLabel &&
                                      !vm.active &&
                                      vm.orbState == OrbState.idle
                                  ? 'Tap to start'
                                  : null,
                            ),
                          ),
                        ),
                        if (ending)
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: Text(
                              widget.endingLabel,
                              style: TextStyle(color: p.textSecondary),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: hasText
                        ? ShaderMask(
                            blendMode: BlendMode.dstIn,
                            shaderCallback: (bounds) {
                              final edge =
                                  (line / bounds.height).clamp(0.0, 0.5);
                              return LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: const [
                                  Colors.transparent,
                                  Colors.black,
                                  Colors.black,
                                  Colors.transparent,
                                ],
                                stops: [0, edge, 1 - edge, 1],
                              ).createShader(bounds);
                            },
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(24, line, 24, 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  LiveTurn(
                                    viewModel: vm,
                                    processing: processing,
                                    heard: heard,
                                    bottomInset: showOptions ? 0 : line,
                                  ),
                                  if (showOptions) ...[
                                    OptionList(
                                      // A new question starts a fresh list.
                                      key: ObjectKey(question),
                                      options: options,
                                      selected: vm.selectedOption,
                                      onChoose: vm.chooseOption,
                                    ),
                                    SizedBox(height: line),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              );
            },
          ),
        ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text(
              notice,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.error, fontSize: 13),
            ),
          ),
        SessionControlBar(
          muted: vm.muted,
          ending: ending,
          voiceName: voice,
          onEnd: widget.showEndButton && vm.active
              ? () async {
                  await vm.end();
                  if (mounted) widget.onEnded?.call();
                }
              : null,
          onMic: vm.toggleMic,
          onChat: () => setState(() => _transcript = true),
          onVoice: widget.onPickVoice,
          playState: _playState(vm),
          onPlay: _togglePlay(vm, latestOnly: true),
        ),
      ],
    );
  }
}
