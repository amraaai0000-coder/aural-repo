import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/turn_models.dart';
import '../models/voice_session_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../viewmodels/settings_viewmodel.dart';
import 'aural_orb.dart';

/// A (pronunciation) with the space before it: read on screen, never spoken.
final _bracket = RegExp(r'\s*\([^()]*\)');

/// How many characters of [text] are spoken.
int spokenTextLength(String text) => text.replaceAll(_bracket, '').length;

/// Index in [text] reached after [heard] spoken characters. A bracket takes no
/// time: it appears whole as soon as the words before it have been typed.
int revealIndex(String text, int heard) {
  var left = heard;
  var at = 0;
  for (final match in _bracket.allMatches(text)) {
    final plain = match.start - at;
    if (left < plain) return at + left;
    left -= plain;
    at = match.end;
  }
  return math.min(at + left, text.length);
}

Color _auralBlue(BuildContext context) =>
    context.palette.isDark ? AppColors.auralBlue : const Color(0xFF2B6CA3);

/// One plain line, never a bubble. The learner's starts with "You:". An AI line
/// starts with its small orb, a play button or the agent icon, then ":-".
class TurnText extends StatelessWidget {
  const TurnText({
    super.key,
    required this.message,
    this.dimmed = false,
    this.marked = false,
    this.voiceId,
    this.playing = false,
    this.agent = false,
    this.onPlay,
    this.spoken,
  });

  /// Characters heard so far; later words are not shown. Null shows all.
  final int? spoken;

  /// Starts an AI message with its icon and ":-".
  final bool marked;

  /// Voice of the small orb.
  final String? voiceId;

  /// This message's audio is playing.
  final bool playing;

  /// Shows the agent icon instead of the play button while nothing plays.
  final bool agent;
  final VoidCallback? onPlay;

  final ChatMessage message;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final blue = _auralBlue(context);
    final bodyColor = dimmed
        ? (message.fromUser ? p.textSecondary : blue)
        : p.textPrimary;
    final font = context.select<SettingsViewModel, String?>(
      (settings) => settings.chatFontFamily,
    );
    final icon = playing || agent || onPlay != null;
    return Text.rich(
      TextSpan(
        children: [
          if (message.fromUser)
            TextSpan(text: 'You: ', style: TextStyle(color: p.textMuted))
          else if (marked) ...[
            if (icon)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: ReplyMark(
                  playing: playing,
                  agent: agent,
                  voiceId: voiceId,
                  onPlay: onPlay,
                ),
              ),
            TextSpan(text: icon ? ' :- ' : ':- ', style: TextStyle(color: blue)),
          ],
          if (spoken == null)
            TextSpan(text: message.text, style: TextStyle(color: bodyColor))
          else
            for (final word in RegExp(r'\([^()]*\)|\s+|[^\s(]+|\(').allMatches(message.text))
              if (word.start < spoken!)
                TextSpan(text: word[0], style: TextStyle(color: bodyColor)),
          // The reply is here but its audio has not started yet.
          if (spoken == 0 && !message.fromUser)
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: TypingDots(),
            ),
          if (spoken == null && message.extra.isNotEmpty)
            TextSpan(
              text: '\n\n${message.extra}',
              style: TextStyle(color: p.textSecondary),
            ),
        ],
      ),
      style: TextStyle(fontSize: 16, height: 1.45, fontFamily: font),
    );
  }
}

/// The start of an AI line: the small orb of the voice while it is heard,
/// otherwise a play button or the agent (robot) line icon.
class ReplyMark extends StatelessWidget {
  const ReplyMark({
    super.key,
    required this.playing,
    this.agent = false,
    this.voiceId,
    this.onPlay,
  });

  /// About one line of text.
  static const double size = 24;

  final bool playing;
  final bool agent;
  final String? voiceId;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: playing
            ? AuralOrb(
                key: const ValueKey('orb'),
                size: size,
                voiceId: voiceId,
                state: OrbState.speaking,
              )
            : IconButton(
                key: ValueKey(agent ? 'agent' : 'play'),
                tooltip: 'Play',
                onPressed: onPlay,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: size, height: size),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                // The agent icon keeps its colour when it cannot be tapped.
                disabledColor: _auralBlue(context),
                icon: Icon(
                  agent ? Icons.smart_toy_outlined : Icons.play_circle_outline,
                  size: agent ? 20 : 22,
                  color: _auralBlue(context),
                ),
              ),
      ),
    );
  }
}

/// Shown while the reply is on its way: the agent icon on the voice screen, the
/// small orb in the chat view.
class PendingReply extends StatelessWidget {
  const PendingReply({super.key, this.marked = false, this.voiceId});

  final bool marked;
  final String? voiceId;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ReplyMark(playing: marked, agent: !marked, voiceId: voiceId),
        Text(
          ' :- ',
          style: TextStyle(color: _auralBlue(context), fontSize: 16),
        ),
        const TypingDots(),
      ],
    );
  }
}

/// Three dots that hop one after another.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 0..1 height of dot [i]: each rises and falls a little after the one before.
  double _lift(int i) {
    final t = (_controller.value - i * 0.18) % 1.0;
    return t < 0.4 ? math.sin(t / 0.4 * math.pi) : 0;
  }

  @override
  Widget build(BuildContext context) {
    final color = context.palette.textPrimary.withValues(alpha: 0.75);
    return SizedBox(
      height: 18,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(0, -5 * _lift(i)),
                child: Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
