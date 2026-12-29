import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// One size for every icon on the Practice and Roleplay screens.
const double kSessionIconSize = 24;

enum PlayState { play, loading, pause }

/// Play or pause in a circle.
class PlayButton extends StatelessWidget {
  const PlayButton({super.key, required this.state, this.onPressed});

  final PlayState state;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final loading = state == PlayState.loading;
    final pause = state == PlayState.pause;
    final enabled = onPressed != null && !loading;
    return IconButton(
      tooltip: loading ? 'Loading reply' : (pause ? 'Pause' : 'Play'),
      onPressed: enabled ? onPressed : null,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      icon: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: pause ? AppColors.orbCyan : p.borderStrong,
            width: 1.5,
          ),
        ),
        child: Icon(
          pause ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: kSessionIconSize,
          color: pause
              ? AppColors.orbCyan
              : (enabled ? p.textSecondary : p.textMuted),
        ),
      ),
    );
  }
}

class VoicePill extends StatelessWidget {
  const VoicePill({super.key, required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.isDark ? AppColors.pillDark : p.surfaceElevated,
      shape: StadiumBorder(side: BorderSide(color: p.borderStrong)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 9, 10, 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.textPrimary, fontSize: 14),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right, size: 18, color: p.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sits directly on the page: no divider above and no strip behind.
class SessionControlBar extends StatelessWidget {
  const SessionControlBar({
    super.key,
    required this.muted,
    required this.voiceName,
    required this.onMic,
    required this.onChat,
    required this.onVoice,
    this.onEnd,
    this.ending = false,
    this.playState = PlayState.play,
    this.onPlay,
  });

  final PlayState playState;

  /// Null while there is nothing to play.
  final VoidCallback? onPlay;

  final bool muted;
  final bool ending;
  final String voiceName;

  /// When set, the red end-call button is shown left of the mic.
  final VoidCallback? onEnd;
  final VoidCallback onMic;
  final VoidCallback onChat;
  final VoidCallback onVoice;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.textSecondary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Row(
        children: [
          if (ending)
            const SizedBox.square(
              dimension: 48,
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (onEnd != null)
            IconButton(
              tooltip: 'End session',
              onPressed: onEnd,
              style: IconButton.styleFrom(
                backgroundColor: AppColors.dangerIcon.withValues(alpha: 0.14),
                side: const BorderSide(color: AppColors.dangerBorder),
              ),
              icon: const Icon(
                Icons.call_end_outlined,
                size: kSessionIconSize,
                color: AppColors.dangerIcon,
              ),
            ),
          IconButton(
            tooltip: muted ? 'Unmute' : 'Mic',
            onPressed: ending ? null : onMic,
            icon: Icon(
              muted ? Icons.mic_off_outlined : Icons.mic_none_rounded,
              size: kSessionIconSize,
              color: color,
            ),
          ),
          IconButton(
            tooltip: 'Transcript',
            onPressed: onChat,
            icon: Icon(
              Icons.chat_outlined,
              size: kSessionIconSize,
              color: color,
            ),
          ),
          PlayButton(state: playState, onPressed: onPlay),
          const SizedBox(width: 4),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: VoicePill(name: voiceName, onTap: onVoice),
            ),
          ),
        ],
      ),
    );
  }
}
