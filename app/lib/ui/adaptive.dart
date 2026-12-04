import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:una/una.dart';

import '../theme.dart';

/// Widgets que eligen su implementación por plataforma: Material 3 en Android,
/// `una` (Liquid Glass) en iOS y macOS. Las pantallas usan estos y no saben
/// de cuál se trata.

/// App raíz: [m.MaterialApp] en Android, [UnaApp] en iOS.
class AdaptiveApp extends StatelessWidget {
  const AdaptiveApp({super.key, required this.mode, required this.home});
  final AppMode mode;
  final Widget home;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      return m.MaterialApp(
        title: 'PixelBelt',
        debugShowCheckedModeBanner: false,
        theme: materialTheme(Brightness.light),
        darkTheme: materialTheme(Brightness.dark),
        themeMode: switch (mode) {
          AppMode.light => m.ThemeMode.light,
          AppMode.dark => m.ThemeMode.dark,
          AppMode.system => m.ThemeMode.system,
        },
        home: _Sides(home),
      );
    }
    return UnaApp(
      title: 'PixelBelt',
      theme: pixelTheme(Brightness.light),
      darkTheme: pixelTheme(Brightness.dark),
      themeMode: switch (mode) {
        AppMode.light => UnaThemeMode.light,
        AppMode.dark => UnaThemeMode.dark,
        AppMode.system => UnaThemeMode.system,
      },
      home: _Sides(home),
    );
  }
}

/// Respeta muescas y barras laterales al girar el celu.
class _Sides extends StatelessWidget {
  const _Sides(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: V.bg,
    child: SafeArea(top: false, bottom: false, child: child),
  );
}

/// Marco simple de pantalla (sin barras), para la conexión y los tests.
class AScaffold extends StatelessWidget {
  const AScaffold({
    super.key,
    required this.body,
    this.resizeToAvoidBottomInset = true,
  });
  final Widget body;
  final bool resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) => isMaterial
      ? m.Scaffold(
          resizeToAvoidBottomInset: resizeToAvoidBottomInset,
          body: body,
        )
      : UnaScaffold(
          resizeToAvoidBottomInset: resizeToAvoidBottomInset,
          body: body,
        );
}

enum AKind { filled, outline, ghost, destructive }

/// Botón: filled / outlined / text de Material 3, o `UnaButton` en iOS.
/// [unaStyle] y [color] solo afectan a iOS salvo [color] en `ghost`.
class AButton extends StatelessWidget {
  const AButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.kind = AKind.filled,
    this.small = false,
    this.unaStyle,
    this.color,
  });
  const AButton.outline({
    super.key,
    required this.onPressed,
    required this.child,
    this.small = false,
    this.unaStyle,
    this.color,
  }) : kind = AKind.outline;
  const AButton.ghost({
    super.key,
    required this.onPressed,
    required this.child,
    this.small = false,
    this.unaStyle,
    this.color,
  }) : kind = AKind.ghost;
  const AButton.destructive({
    super.key,
    required this.onPressed,
    required this.child,
    this.small = false,
    this.unaStyle,
    this.color,
  }) : kind = AKind.destructive;

  final VoidCallback? onPressed;
  final Widget child;
  final AKind kind;
  final bool small;
  final UnaButtonTheme Function(BuildContext)? unaStyle;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      final cs = m.Theme.of(context).colorScheme;
      final base = m.ButtonStyle(
        visualDensity: small ? m.VisualDensity.compact : null,
        foregroundColor: color == null ? null : m.WidgetStatePropertyAll(color),
      );
      return switch (kind) {
        AKind.filled => m.FilledButton(
          onPressed: onPressed,
          style: base,
          child: child,
        ),
        AKind.outline => m.OutlinedButton(
          onPressed: onPressed,
          style: base,
          child: child,
        ),
        AKind.ghost => m.TextButton(
          onPressed: onPressed,
          style: base,
          child: child,
        ),
        AKind.destructive => m.FilledButton(
          onPressed: onPressed,
          style: base.copyWith(
            backgroundColor: m.WidgetStatePropertyAll(cs.error),
            foregroundColor: m.WidgetStatePropertyAll(cs.onError),
          ),
          child: child,
        ),
      };
    }
    final style =
        unaStyle?.call(context) ??
        (color == null ? null : UnaButtonTheme(foregroundColor: color));
    final size = small ? UnaButtonSize.sm : UnaButtonSize.regular;
    return switch (kind) {
      AKind.filled => UnaButton(
        onPressed: onPressed,
        size: size,
        style: style,
        child: child,
      ),
      AKind.outline => UnaButton.outline(
        onPressed: onPressed,
        size: size,
        style: style,
        child: child,
      ),
      AKind.ghost => UnaButton.ghost(
        onPressed: onPressed,
        size: size,
        style: style,
        child: child,
      ),
      AKind.destructive => UnaButton.destructive(
        onPressed: onPressed,
        size: size,
        style: style,
        child: child,
      ),
    };
  }
}

class AIconButton extends StatelessWidget {
  const AIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.outline = false,
    this.unaStyle,
  });
  final Widget icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool outline;
  final UnaButtonTheme Function(BuildContext)? unaStyle;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      return outline
          ? m.IconButton.outlined(
              onPressed: onPressed,
              tooltip: tooltip,
              icon: icon,
            )
          : m.IconButton(onPressed: onPressed, tooltip: tooltip, icon: icon);
    }
    return outline
        ? UnaIconButton.outline(
            tooltip: tooltip,
            semanticLabel: tooltip,
            onPressed: onPressed,
            icon: icon,
            style: unaStyle?.call(context),
          )
        : UnaIconButton.ghost(
            tooltip: tooltip,
            semanticLabel: tooltip,
            onPressed: onPressed,
            icon: icon,
            style: unaStyle?.call(context),
          );
  }
}

class ASlider extends StatelessWidget {
  const ASlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
  });
  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      return m.Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }
    return UnaSlider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      trackHeight: 2,
      activeTrackColor: V.text,
      inactiveTrackColor: V.border,
      thumbColor: V.text,
      onChanged: onChanged,
      onChangeEnd: onChangeEnd,
    );
  }
}

class ASwitch extends StatelessWidget {
  const ASwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      return m.Switch(
        value: value,
        onChanged: onChanged,
        thumbIcon: m.WidgetStateProperty.resolveWith(
          (s) => s.contains(m.WidgetState.selected)
              ? const PhosphorIcon(PhosphorIconsBold.check)
              : null,
        ),
      );
    }
    return UnaSwitch(
      value: value,
      onChanged: onChanged,
      thumbColor: value ? V.bg : V.muted,
      checkedTrackColor: V.text,
      uncheckedTrackColor: V.bg,
    );
  }
}

class AProgressBar extends StatelessWidget {
  const AProgressBar({
    super.key,
    this.value,
    this.height = 4,
    this.color,
    this.trackColor,
    this.borderRadius,
    this.keepColor = false,
  });
  final double? value;
  final double height;
  final Color? color;
  final Color? trackColor;
  final BorderRadius? borderRadius;

  /// En Material 3 usa [color] y [trackColor] (por defecto toma los del tema).
  final bool keepColor;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      return m.LinearProgressIndicator(
        value: value,
        minHeight: height < 4 ? 4 : height,
        color: keepColor ? color : null,
        backgroundColor: keepColor ? trackColor : null,
        borderRadius: BorderRadius.circular(height < 4 ? 2 : height / 2),
      );
    }
    return UnaProgressBar(
      value: value,
      height: height,
      color: color,
      trackColor: trackColor,
      borderRadius: borderRadius,
    );
  }
}

class ASpinner extends StatelessWidget {
  const ASpinner({super.key, this.size = 16, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => isMaterial
      ? SizedBox(
          width: size,
          height: size,
          child: m.CircularProgressIndicator(strokeWidth: 2, color: color),
        )
      : UnaSpinner(size: size, color: color);
}

class ADivider extends StatelessWidget {
  const ADivider({super.key});

  @override
  Widget build(BuildContext context) => isMaterial
      ? const m.Divider(height: 1)
      : const UnaDivider(margin: EdgeInsets.zero);
}

class ATextField extends StatelessWidget {
  const ATextField({
    super.key,
    this.controller,
    this.focusNode,
    this.enabled = true,
    this.maxLength,
    this.maxLines = 1,
    this.minLines,
    this.onChanged,
    this.placeholder,
  });
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool enabled;
  final int? maxLength;
  final int? maxLines;
  final int? minLines;
  final ValueChanged<String>? onChanged;
  final String? placeholder;

  @override
  Widget build(BuildContext context) {
    if (isMaterial) {
      return m.TextField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: minLines,
        onChanged: onChanged,
        decoration: m.InputDecoration(
          hintText: placeholder,
          border: const m.OutlineInputBorder(),
        ),
      );
    }
    return UnaTextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      maxLength: maxLength,
      maxLines: maxLines,
      minLines: minLines,
      onChanged: onChanged,
      placeholder: placeholder == null ? null : Text(placeholder!),
    );
  }
}

/// Aviso breve: SnackBar en Material 3, toast de `una` en iOS.
void showToast(BuildContext context, String message) {
  if (isMaterial) {
    m.ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        m.SnackBar(
          content: Text(message),
          behavior: m.SnackBarBehavior.floating,
        ),
      );
  } else {
    UnaToaster.of(context).show(UnaToast(title: Text(message)));
  }
}

/// Hoja inferior modal: bottom sheet de Material 3 o `UnaSheet`.
/// [unaBackground] solo afecta a iOS.
Future<T?> showASheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? unaBackground,
}) {
  if (isMaterial) {
    return m.showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SingleChildScrollView(child: builder(ctx)),
    );
  }
  return showUnaSheet<T>(
    context: context,
    builder: (ctx) => UnaSheet(
      style: UnaSheetTheme(
        backgroundColor: unaBackground ?? V.surface,
        border: Border.all(color: V.border),
      ),
      child: builder(ctx),
    ),
  );
}

/// Diálogo de confirmación. Devuelve true si se confirma.
Future<bool?> showAConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Cancelar',
  bool destructive = false,
}) {
  if (isMaterial) {
    return m.showDialog<bool>(
      context: context,
      builder: (ctx) => m.AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          m.TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancelLabel),
          ),
          m.TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: destructive
                ? m.TextButton.styleFrom(
                    foregroundColor: m.Theme.of(ctx).colorScheme.error,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }
  return showUnaDialog<bool>(
    context: context,
    builder: (ctx) => UnaDialog(
      title: Text(title),
      description: Text(body),
      actions: [
        UnaButton.outline(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancelLabel),
        ),
        destructive
            ? UnaButton.destructive(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirmLabel),
              )
            : UnaButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirmLabel),
              ),
      ],
    ),
  );
}

/// Pestaña con vista previa + controles + botón fijo abajo.
/// Vertical: todo en una lista. Apaisado: la vista previa queda fija a la
/// izquierda y los controles scrollean a la derecha.
class SplitTab extends StatelessWidget {
  const SplitTab({
    super.key,
    required this.preview,
    required this.children,
    required this.footer,
    this.top = 12,
    this.gap = 20,
    this.physics,
  });

  final ScrollPhysics? physics;
  final Widget preview, footer;
  final List<Widget> children;
  final double top, gap;

  @override
  Widget build(BuildContext context) {
    if (!isLandscape(context)) {
      return Column(
        children: [
          Expanded(
            child: ListView(
              physics: physics,
              padding: insetTop(context, EdgeInsets.fromLTRB(20, top, 20, 16)),
              children: [
                preview,
                SizedBox(height: gap),
                ...children,
              ],
            ),
          ),
          Padding(
            padding: insetBottom(
              context,
              const EdgeInsets.fromLTRB(20, 0, 20, 16),
            ),
            child: footer,
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Padding(
            padding: insetBottom(
              context,
              insetTop(context, const EdgeInsets.fromLTRB(20, 12, 8, 16)),
            ),
            child: Center(child: SingleChildScrollView(child: preview)),
          ),
        ),
        Expanded(
          flex: 6,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  physics: physics,
                  padding: insetTop(
                    context,
                    EdgeInsets.fromLTRB(12, top, 20, 16),
                  ),
                  children: children,
                ),
              ),
              Padding(
                padding: insetBottom(
                  context,
                  const EdgeInsets.fromLTRB(12, 0, 20, 12),
                ),
                child: footer,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
