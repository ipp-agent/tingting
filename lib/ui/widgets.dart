import 'package:flutter/material.dart';

import '../models.dart';
import 'theme.dart';

/// 统一的封面组件。
///
/// 没有封面地址时（大量公开接口只给标题），用标题首字生成一张
/// 确定性的“字体封面”，比灰色占位块更接近一本真实的书。
class CoverImage extends StatelessWidget {
  const CoverImage({
    Key? key,
    required this.url,
    this.title = '',
    this.width,
    this.height,
    this.radius = AppTheme.rMd,
    this.showPlayBadge = false,
  }) : super(key: key);

  final String url;
  final String title;
  final double? width;
  final double? height;
  final double radius;
  final bool showPlayBadge;

  @override
  Widget build(BuildContext context) {
    final Widget content = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: url.isEmpty ? _placeholder(context) : _network(context),
      ),
    );
    if (!showPlayBadge) return content;
    return Stack(
      children: <Widget>[
        content,
        Positioned(
          right: 8,
          bottom: 8,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).colorScheme.surface.withOpacity(0.92),
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              size: 21,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _network(BuildContext context) {
    return Image.network(
      url,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      loadingBuilder: (
        BuildContext context,
        Widget child,
        ImageChunkEvent? progress,
      ) {
        if (progress == null) return child;
        return _placeholder(context);
      },
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
          _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<Color> palette = _palette(scheme);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color start = isDark
        ? Color.alphaBlend(palette[0].withOpacity(0.78), scheme.surface)
        : palette[0];
    final String trimmed = title.trim();
    final String initial = trimmed.isEmpty ? '' : trimmed.substring(0, 1);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double side = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : (constraints.maxHeight.isFinite ? constraints.maxHeight : 96);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                start,
                Color.alphaBlend(start.withOpacity(0.32), palette[1]),
              ],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Positioned(
                right: -side * 0.16,
                bottom: -side * 0.2,
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: side * 0.66,
                  color: palette[1].withOpacity(0.16),
                ),
              ),
              if (initial.isNotEmpty)
                Padding(
                  padding: EdgeInsets.all(side * 0.13),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(
                      initial,
                      style: TextStyle(
                        fontSize: side * 0.44,
                        height: 1,
                        fontWeight: FontWeight.w700,
                        color: palette[1].withOpacity(0.92),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  List<Color> _palette(ColorScheme scheme) {
    final int hash = title.isEmpty
        ? url.hashCode
        : title.codeUnits.fold<int>(0, (int sum, int unit) => sum + unit);
    switch (hash % 4) {
      case 1:
        return <Color>[scheme.secondaryContainer, scheme.onSecondaryContainer];
      case 2:
        return <Color>[scheme.tertiaryContainer, scheme.onTertiaryContainer];
      case 3:
        return <Color>[
          Color.alphaBlend(
            scheme.tertiaryContainer.withOpacity(0.45),
            scheme.primaryContainer,
          ),
          scheme.onPrimaryContainer,
        ];
      default:
        return <Color>[scheme.primaryContainer, scheme.onPrimaryContainer];
    }
  }
}

/// 网格里的书卡片：封面 + 标题 + 元信息。
class BookCard extends StatelessWidget {
  const BookCard({
    Key? key,
    required this.book,
    required this.onTap,
    this.sourceLabel = '',
  }) : super(key: key);

  final Book book;
  final VoidCallback onTap;
  final String sourceLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String meta = <String>[
      if (book.author.isNotEmpty) book.author,
      if (book.chapters.isNotEmpty) '${book.chapters.length} 集',
      if (book.author.isEmpty && book.chapters.isEmpty) sourceLabel,
    ].where((String value) => value.isNotEmpty).join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.rLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AspectRatio(
            aspectRatio: 3 / 4,
            child: CoverImage(
              url: book.coverUrl,
              title: book.title,
              radius: AppTheme.rLg,
              showPlayBadge: true,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 42,
            child: Text(
              book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall!.copyWith(height: 1.4),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            meta.isEmpty ? '有声内容' : meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 网格的统一度量：给定可用宽度，算出列数与每格高度。
/// 发现页、书架收藏页共用，保证两处封面大小一致。
class BookGridMetrics {
  const BookGridMetrics._();

  static SliverGridDelegateWithFixedCrossAxisCount delegate(
    double availableWidth,
  ) {
    final int columns = (availableWidth / 112).floor().clamp(2, 6);
    final double tileWidth = (availableWidth - (columns - 1) * 14) / columns;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisExtent: tileWidth * 4 / 3 + 78,
      crossAxisSpacing: 14,
      mainAxisSpacing: 18,
    );
  }
}

/// 列表里的书条目：整块可点的 MD3 卡片。
class BookTileCard extends StatelessWidget {
  const BookTileCard({
    Key? key,
    required this.book,
    required this.onTap,
    this.subtitle,
    this.progress,
    this.progressLabel = '',
    this.highlight = false,
  }) : super(key: key);

  final Book book;
  final VoidCallback onTap;
  final String? subtitle;
  final double? progress;
  final String progressLabel;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String info = subtitle ??
        <String>[
          if (book.author.isNotEmpty) book.author,
          if (book.chapters.isNotEmpty) '${book.chapters.length} 集',
          book.category,
        ].where((String value) => value.isNotEmpty).join(' · ');

    return Card(
      color: highlight ? scheme.primaryContainer.withOpacity(0.55) : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              CoverImage(
                url: book.coverUrl,
                title: book.title,
                width: 56,
                height: 74,
                radius: AppTheme.rSm,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge!.copyWith(
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                    if (info.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        info,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (progress != null) ...<Widget>[
                      const SizedBox(height: 10),
                      ProgressLine(value: progress!),
                      if (progressLabel.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          progressLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall!.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TonalIconButton(
                icon: Icons.play_arrow_rounded,
                tooltip: '播放',
                onPressed: onTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// MD3 filter chip 的封装：选中态用 secondaryContainer，未选中只留描边。
/// 直接写 ChoiceChip 时标签颜色不会跟着状态走，这里统一处理。
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    Key? key,
    required this.label,
    required this.selected,
    required this.onTap,
  }) : super(key: key);

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (bool _) => onTap(),
      avatar: selected
          ? Icon(
              Icons.check_rounded,
              size: 16,
              color: scheme.onSecondaryContainer,
            )
          : null,
      backgroundColor: Colors.transparent,
      selectedColor: scheme.secondaryContainer,
      side: BorderSide(
        color: selected ? Colors.transparent : scheme.outlineVariant,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rSm),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      labelStyle: theme.textTheme.labelLarge!.copyWith(
        color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
      ),
    );
  }
}

/// 主按钮（MD3 filled button）。
///
/// 工程跑在 Flutter 3.0 上，还没有 `FilledButton`，这里用 `ElevatedButton`
/// 套 MD3 的 filled 规格实现，视觉与语义一致。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    Key? key,
    required this.label,
    this.icon,
    this.onPressed,
    this.expanded = false,
  }) : super(key: key);

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return _Elevated(
      label: label,
      icon: icon,
      onPressed: onPressed,
      expanded: expanded,
      background: scheme.primary,
      foreground: scheme.onPrimary,
      horizontalPadding: 24,
      style: theme.textTheme.labelLarge,
    );
  }
}

/// 次按钮（MD3 tonal button）：用在“保存 / 添加”这类不必抢焦点的地方。
class TonalButton extends StatelessWidget {
  const TonalButton({
    Key? key,
    required this.label,
    this.icon,
    this.onPressed,
    this.expanded = false,
  }) : super(key: key);

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return _Elevated(
      label: label,
      icon: icon,
      onPressed: onPressed,
      expanded: expanded,
      background: scheme.secondaryContainer,
      foreground: scheme.onSecondaryContainer,
      horizontalPadding: 20,
      style: theme.textTheme.labelLarge,
    );
  }
}

/// 两个 MD3 按钮共用的底板：圆角胶囊 + 0 高度投影 + 正确的禁用态。
class _Elevated extends StatelessWidget {
  const _Elevated({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.expanded,
    required this.background,
    required this.foreground,
    required this.horizontalPadding,
    required this.style,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expanded;
  final Color background;
  final Color foreground;
  final double horizontalPadding;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget button = ElevatedButton(
      onPressed: onPressed,
      style: ButtonStyle(
        backgroundColor: MaterialStateProperty.resolveWith<Color>(
          (Set<MaterialState> states) => states.contains(MaterialState.disabled)
              ? scheme.onSurface.withOpacity(0.12)
              : background,
        ),
        foregroundColor: MaterialStateProperty.resolveWith<Color>(
          (Set<MaterialState> states) => states.contains(MaterialState.disabled)
              ? scheme.onSurface.withOpacity(0.38)
              : foreground,
        ),
        elevation: MaterialStateProperty.all<double>(0),
        minimumSize: MaterialStateProperty.all<Size>(const Size(0, 48)),
        padding: MaterialStateProperty.all<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: horizontalPadding),
        ),
        textStyle: MaterialStateProperty.all<TextStyle?>(style),
        shape: MaterialStateProperty.all<OutlinedBorder>(
          const StadiumBorder(),
        ),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 20),
            const SizedBox(width: 8),
          ],
          Text(label),
        ],
      ),
    );
    if (!expanded) return button;
    return SizedBox(width: double.infinity, child: button);
  }
}

/// 圆角进度条，比默认 LinearProgressIndicator 更贴合 MD3 的柔和感。
class ProgressLine extends StatelessWidget {
  const ProgressLine({
    Key? key,
    required this.value,
    this.height = 4,
    this.color,
  }) : super(key: key);

  final double value;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: scheme.surfaceVariant,
        valueColor: AlwaysStoppedAnimation<Color>(color ?? scheme.primary),
      ),
    );
  }
}

/// 圆形 tonal 图标按钮：MD3 里的 secondary action。
class TonalIconButton extends StatelessWidget {
  const TonalIconButton({
    Key? key,
    required this.icon,
    required this.onPressed,
    this.tooltip = '',
    this.size = 40,
    this.iconSize = 20,
    this.filled = false,
  }) : super(key: key);

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final double iconSize;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Widget button = SizedBox(
      width: size,
      height: size,
      child: Material(
        shape: const CircleBorder(),
        color: filled ? scheme.primary : scheme.secondaryContainer,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Icon(
            icon,
            size: iconSize,
            color: filled ? scheme.onPrimary : scheme.onSecondaryContainer,
          ),
        ),
      ),
    );
    if (tooltip.isEmpty) return button;
    return Tooltip(message: tooltip, child: button);
  }
}

/// 小节标题：左侧标题 + 可选说明 + 可选动作。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    Key? key,
    required this.title,
    this.subtitle = '',
    this.action,
  }) : super(key: key);

  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        20,
        AppTheme.gutter,
        12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.titleMedium),
                if (subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// 空态：图标 + 主文案 + 辅助说明 + 可选按钮。
class EmptyView extends StatelessWidget {
  const EmptyView({
    Key? key,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.title = '',
    this.actionLabel = '',
    this.onAction,
  }) : super(key: key);

  final String message;
  final IconData icon;
  final String title;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: AppTheme.containerOf(scheme),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            if (title.isNotEmpty) ...<Widget>[
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (actionLabel.isNotEmpty && onAction != null) ...<Widget>[
              const SizedBox(height: 20),
              TonalButton(
                onPressed: onAction,
                label: actionLabel,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({Key? key, this.message = '正在加载…'}) : super(key: key);

  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: theme.textTheme.bodyMedium!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 弹窗 / 底部面板顶部的小横条，提示可以下拉关闭。
class SheetGrabber extends StatelessWidget {
  const SheetGrabber({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 4,
      margin: const EdgeInsets.only(top: 12, bottom: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outlineVariant,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

/// 小号信息标签（数据源、集数、时长等）。
class InfoPill extends StatelessWidget {
  const InfoPill({
    Key? key,
    required this.label,
    this.icon,
    this.tone = InfoPillTone.neutral,
  }) : super(key: key);

  final String label;
  final IconData? icon;
  final InfoPillTone tone;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color background;
    final Color foreground;
    switch (tone) {
      case InfoPillTone.primary:
        background = scheme.primaryContainer.withOpacity(0.7);
        foreground = scheme.onPrimaryContainer;
        break;
      case InfoPillTone.secondary:
        background = scheme.secondaryContainer.withOpacity(0.7);
        foreground = scheme.onSecondaryContainer;
        break;
      case InfoPillTone.neutral:
        background = AppTheme.containerOf(scheme);
        foreground = scheme.onSurfaceVariant;
        break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.rXs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall!.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

enum InfoPillTone { neutral, primary, secondary }

/// 页面大标题：MD3 的 large top app bar 语义（可滚动离开，不做固定栏）。
class PageHeader extends StatelessWidget {
  const PageHeader({
    Key? key,
    required this.title,
    this.subtitle = '',
    this.action,
  }) : super(key: key);

  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTheme.gutter,
        12,
        AppTheme.gutter - 8,
        4,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: theme.textTheme.displaySmall),
                if (subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 4), child: action!),
        ],
      ),
    );
  }
}

/// 胶囊样式的横向筛选条（分类、数据源细分）。
class PillTabs extends StatelessWidget {
  const PillTabs({
    Key? key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: AppTheme.gutter - 4),
  }) : super(key: key);

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: labels.length,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final bool selected = i == index;
          return Material(
            color: selected ? scheme.primary : AppTheme.containerOf(scheme),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onChanged(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(
                    labels[i],
                    style: theme.textTheme.labelLarge!.copyWith(
                      color:
                          selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
