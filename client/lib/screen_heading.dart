import 'package:material_ui/material_ui.dart';

class ResponsiveHeading extends StatelessWidget {
  const ResponsiveHeading(
    this.title, {
    super.key,
    required this.style,
    this.minSize = 18,
    this.maxLines = 2,
  });

  final String title;
  final TextStyle style;
  final double minSize;
  final int maxLines;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final preferredSize = style.fontSize ?? 22;
      // Leave room for several words per line before the title wraps.
      final fontSize = (constraints.maxWidth / 12)
          .clamp(minSize.clamp(0, preferredSize), preferredSize)
          .toDouble();
      return Semantics(
        header: true,
        child: Text(
          title,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(fontSize: fontSize),
        ),
      );
    },
  );
}

class ScreenHeading extends StatelessWidget {
  const ScreenHeading({
    super.key,
    required this.title,
    required this.style,
    this.minSize = 18,
    this.navigation,
    this.icon,
    this.actions,
  });

  final String title;
  final TextStyle style;
  final double minSize;
  final Widget? navigation, icon, actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stack = constraints.maxWidth < 460 && actions != null;
      final heading = Row(
        children: [
          if (!stack && navigation != null) navigation!,
          if (!stack && icon != null) ...[icon!, const SizedBox(width: 12)],
          Expanded(
            child: ResponsiveHeading(
              title,
              style: style,
              minSize: minSize,
              maxLines: stack ? 3 : 2,
            ),
          ),
          if (!stack && actions != null) actions!,
        ],
      );
      if (!stack) return heading;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (navigation != null) navigation!,
              if (icon != null) icon!,
              const Spacer(),
              actions!,
            ],
          ),
          const SizedBox(height: 6),
          heading,
        ],
      );
    },
  );
}
