import 'package:flutter/material.dart';
import '../models/survey_models.dart';

class DistoModelToggle extends StatelessWidget {
  final DistoModel selectedModel;
  final bool disabled;
  final ValueChanged<DistoModel> onChanged;
  final Color? borderColor;
  final Color? backgroundColor;

  const DistoModelToggle({
    super.key,
    required this.selectedModel,
    required this.disabled,
    required this.onChanged,
    this.borderColor,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: backgroundColor ?? theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor ??
              (isDark ? const Color(0xFF44403C) : const Color(0xFFD6D3D1)),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildChip(
            context,
            model: DistoModel.classic,
            label: 'Classic',
            assetPath: 'assets/disto_classic.png',
          ),
          const SizedBox(width: 2),
          _buildChip(
            context,
            model: DistoModel.d5,
            label: 'D5',
            assetPath: 'assets/disto_d5.png',
          ),
        ],
      ),
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required DistoModel model,
    required String label,
    required String assetPath,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = selectedModel == model;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: disabled ? null : () => onChanged(model),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFDC2626).withAlpha(24)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFFDC2626) : Colors.transparent,
            width: 1.1,
          ),
        ),
        child: Opacity(
          opacity: disabled ? 0.55 : 1.0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/disto_button_symbol.png',
                width: 17,
                height: 17,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.adjust,
                  size: 15,
                  color: Color(0xFFE30613),
                ),
              ),
              const SizedBox(width: 5),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Disto',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      height: 1.05,
                      color: selected
                          ? const Color(0xFFDC2626)
                          : (isDark ? Colors.white70 : Colors.black87),
                    ),
                  ),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                      height: 1.05,
                      color: selected ? const Color(0xFFDC2626) : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
