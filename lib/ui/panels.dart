import 'package:flutter/material.dart';

import 'theme.dart';

/// The dark glass tile everything outside the table sits on.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppTokens.base),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final radius = BorderRadius.circular(AppTokens.radius);
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.panelTop, tokens.panelBottom],
          ),
          borderRadius: radius,
          border: Border.all(color: tokens.hairline),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Small capitals followed by a line that fades out.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppTokens.lg, bottom: AppTokens.md),
    child: LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.85),
            child: Semantics(
              header: true,
              label: text,
              excludeSemantics: true,
              child: Text(text.toUpperCase(), style: context.text.labelSmall),
            ),
          ),
          const SizedBox(width: AppTokens.md),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    context.tokens.hairline,
                    context.tokens.hairline.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A number with its name.
class Figure extends StatelessWidget {
  const Figure(this.label, this.value, {super.key, this.note});
  final String label, value;
  final String? note;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: context.text.bodySmall!.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: context.text.headlineSmall),
        ),
        if (note != null)
          Text(
            note!,
            style: context.text.bodySmall!.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
      ],
    ),
  );
}
