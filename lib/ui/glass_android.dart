import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// Android's take on the app's Liquid Glass look.
///
/// Apple's Liquid Glass is a system material, so the iPhone embeds SwiftUI
/// views that use it (see ios/Runner/AppDelegate.swift). Android has nothing
/// like it, so these widgets draw the same idea in Flutter: a translucent pane
/// that blurs the colourful backdrop behind it, with a bright hairline edge, a
/// soft sheen along the top and a wide, low shadow.
///
/// Put [GlassBackdrop] behind a screen once so the panes have something worth
/// blurring, then use [GlassSurface], [GlassTile], [GlassTabBarView] and
/// [GlassButtonView] on top of it.

/// The colourful, softly lit backdrop the glass panes sit on.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = dark ? const Color(0xFF0A1512) : scheme.surface;
    final bottom = dark
        ? const Color(0xFF06100D)
        : scheme.surfaceContainerLowest;
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, bottom],
              ),
            ),
          ),
        ),
        // Two soft lights give the blur something to bend, so the panes read
        // as glass instead of as flat grey boxes.
        Positioned(
          top: -140,
          right: -90,
          child: _Blob(
            color: scheme.primary.withValues(alpha: dark ? 0.55 : 0.30),
            size: 340,
          ),
        ),
        Positioned(
          bottom: -120,
          left: -80,
          child: _Blob(
            color: scheme.tertiary.withValues(alpha: dark ? 0.45 : 0.24),
            size: 320,
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// One pane of glass: a blurred, tinted, edged surface that floats.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 28,
    this.tint,
    this.blur = 26,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.onTap,
    this.onLongPress,
    this.strength = 1,
  });

  final Widget child;
  final double radius;

  /// Colours the pane (a green call button, a red hang-up button) while
  /// keeping the glass look.
  final Color? tint;
  final double blur;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 0 makes the pane almost clear, 1 is the normal fill.
  final double strength;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tint ?? Theme.of(context).colorScheme.surface;
    final r = BorderRadius.circular(radius);
    final fillTop = base.withValues(alpha: (dark ? 0.34 : 0.50) * strength);
    final fillBottom = base.withValues(alpha: (dark ? 0.18 : 0.30) * strength);
    final edge = Colors.white.withValues(alpha: dark ? 0.22 : 0.55);

    Widget pane = ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [fillTop, fillBottom],
            ),
            border: Border.all(color: edge, width: 1),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );

    if (onTap != null || onLongPress != null) {
      pane = Stack(
        children: [
          pane,
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: r,
                onTap: onTap,
                onLongPress: onLongPress,
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.38 : 0.10),
            blurRadius: 28,
            spreadRadius: -8,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: pane,
    );
  }
}

/// A glass row, the Android stand-in for a list tile on a glass list.
class GlassTile extends StatelessWidget {
  const GlassTile({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.margin = const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    this.radius = 22,
    this.tint,
  });

  final Widget title;
  final Widget? leading;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final EdgeInsetsGeometry margin;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: GlassSurface(
        margin: margin,
        radius: radius,
        tint: tint,
        padding: EdgeInsets.zero,
        onTap: enabled ? onTap : null,
        onLongPress: enabled ? onLongPress : null,
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: r),
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          enabled: enabled,
          onTap: enabled ? onTap : null,
        ),
      ),
    );
  }
}

/// The glass strip behind an app bar, so titles sit on frosted glass.
class GlassBarBackdrop extends StatelessWidget {
  const GlassBarBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.surface.withValues(alpha: dark ? 0.55 : 0.72),
                scheme.surface.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A transparent app bar over [GlassBarBackdrop].
PreferredSizeWidget glassAppBar(
  BuildContext context, {
  required Widget title,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
}) {
  return AppBar(
    title: title,
    actions: actions,
    bottom: bottom,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    flexibleSpace: const GlassBarBackdrop(),
  );
}

/// The floating glass tab bar: a rounded platter with a selection bubble, and
/// (when there are four tabs) the last one as its own round glass button, the
/// way the iPhone draws it.
class GlassTabBarView extends StatelessWidget {
  const GlassTabBarView({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<GlassTabItem> items;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final separateLast = items.length > 3;
    final inBar = separateLast ? items.length - 1 : items.length;
    final barItems = items.take(inBar).toList();
    final lastIndex = items.length - 1;
    final lastIsSelected = selected == lastIndex;
    final bubbleAt = selected >= 0 && selected < inBar ? selected : -1;

    final bubble = AnimatedOpacity(
      duration: const Duration(milliseconds: 120),
      opacity: bubbleAt >= 0 ? 1 : 0,
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        alignment: AlignmentDirectional(
          inBar <= 1 || bubbleAt < 0 ? 0 : (bubbleAt / (inBar - 1)) * 2 - 1,
          0,
        ),
        child: FractionallySizedBox(
          widthFactor: inBar == 0 ? 1 : 1 / inBar,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                color: Colors.white.withValues(alpha: dark ? 0.16 : 0.55),
                border: Border.all(
                  color: Colors.white.withValues(alpha: dark ? 0.22 : 0.75),
                ),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.28),
                    blurRadius: 18,
                    spreadRadius: -6,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final bar = GlassSurface(
      radius: 30,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: 66,
        child: Stack(
          children: [
            bubble,
            Row(
              children: [
                for (var i = 0; i < barItems.length; i++)
                  Expanded(
                    child: _TabButton(
                      item: barItems[i],
                      active: selected == i,
                      onTap: () => onSelected(i),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );

    final lastButton = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelected(lastIndex),
      child: GlassSurface(
        radius: 30,
        tint: lastIsSelected ? scheme.primary : null,
        padding: EdgeInsets.zero,
        child: SizedBox(
          width: 62,
          height: 66,
          child: Center(
            child: Badge(
              isLabelVisible: items[lastIndex].badge > 0,
              label: Text('${items[lastIndex].badge}'),
              child: Icon(
                items[lastIndex].icon,
                size: 24,
                color: lastIsSelected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 6, 16, bottom > 0 ? bottom - 6 : 12),
      child: Row(
        children: [
          Expanded(child: bar),
          if (separateLast) ...[const SizedBox(width: 8), lastButton],
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.item,
    required this.active,
    required this.onTap,
  });

  final GlassTabItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = active ? scheme.onSurface : scheme.onSurfaceVariant;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Badge(
            isLabelVisible: item.badge > 0,
            label: Text('${item.badge}'),
            child: Icon(item.icon, size: 23, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              height: 1.1,
              color: color,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// The Android build of [GlassButton]: a glass capsule, or a round glass
/// button for the call controls, with the same green/red/accent tints.
class GlassButtonView extends StatelessWidget {
  const GlassButtonView({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.tint = GlassTint.none,
    this.round = false,
    this.size = 72,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final GlassTint tint;
  final bool round;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (tint) {
      GlassTint.green => Colors.green,
      GlassTint.red => Colors.red,
      GlassTint.accent => scheme.primary,
      GlassTint.none => null,
    };
    final fg = color == null ? scheme.onSurface : Colors.white;
    final enabled = onTap != null;

    if (round) {
      return Opacity(
        opacity: enabled ? 1 : 0.45,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: GlassSurface(
            radius: size / 2,
            tint: color,
            padding: EdgeInsets.zero,
            blur: 18,
            child: SizedBox.square(
              dimension: size,
              child: Center(child: Icon(icon, size: 30, color: fg)),
            ),
          ),
        ),
      );
    }

    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: GlassSurface(
          radius: 26,
          tint: color,
          padding: EdgeInsets.zero,
          blur: 18,
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The big serif heading the reference layout uses ("Phone", "Contacts").
Widget bigTitle(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
  child: Text(
    text,
    style: TextStyle(
      fontFamily: 'serif',
      fontSize: 34,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
      color: Theme.of(context).colorScheme.onSurface,
    ),
  ),
);
