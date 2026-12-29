import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Answer buttons under a question; "Other" turns into a text box.
class OptionList extends StatefulWidget {
  const OptionList({
    super.key,
    required this.options,
    required this.onChoose,
    this.selected,
  });

  final List<String> options;
  final String? selected;
  final ValueChanged<String> onChoose;

  @override
  State<OptionList> createState() => _OptionListState();
}

class _OptionListState extends State<OptionList> {
  final TextEditingController _text = TextEditingController();
  bool _typing = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  static bool _isOther(String option) => option.toLowerCase() == 'other';

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final typed = selected != null && !widget.options.contains(selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final option in widget.options)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: !_isOther(option)
                ? _button(
                    option,
                    selected: option == selected,
                    onTap: () {
                      setState(() => _typing = false);
                      widget.onChoose(option);
                    },
                  )
                : typed
                    ? _button(selected, selected: true)
                    : _typing
                        ? _field()
                        : _button(
                            option,
                            faded: true,
                            onTap: () => setState(() => _typing = true),
                          ),
          ),
      ],
    );
  }

  Widget _button(
    String label, {
    bool selected = false,
    bool faded = false,
    VoidCallback? onTap,
  }) {
    final p = context.palette;
    // Unselected is white in both themes; selected turns grey on dark and
    // black on light, with white text.
    final Color fill = selected
        ? (p.isDark ? const Color(0xFF6B7280) : AppColors.lightTextPrimary)
        : (faded ? Colors.transparent : Colors.white);
    final Color ink = selected
        ? Colors.white
        : (faded ? p.textMuted : Colors.black);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? Colors.transparent : p.borderStrong,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            alignment: Alignment.centerLeft,
            child: Text(label, style: TextStyle(color: ink, fontSize: 15)),
          ),
        ),
      ),
    );
  }

  Widget _field() {
    final p = context.palette;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: p.borderStrong),
    );
    void send() => widget.onChoose(_text.text);
    return TextField(
      controller: _text,
      autofocus: true,
      textInputAction: TextInputAction.send,
      onSubmitted: (_) => send(),
      style: TextStyle(color: p.textPrimary, fontSize: 15),
      decoration: InputDecoration(
        hintText: 'Other',
        hintStyle: TextStyle(color: p.textMuted),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        enabledBorder: border,
        focusedBorder: border,
        suffixIcon: IconButton(
          tooltip: 'Send',
          onPressed: send,
          icon: Icon(Icons.send, size: 20, color: p.textSecondary),
        ),
      ),
    );
  }
}
