import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

/// Полоса прогресса. Пока доля неизвестна, по ней ходит светлый отрезок:
/// так видно, что приложение работает, а не зависло.
class ProgressStrip extends StatefulWidget {
  const ProgressStrip({
    super.key,
    required this.fraction,
    required this.color,
    this.indeterminate = false,
  });

  final double fraction;
  final bool indeterminate;
  final Color color;

  @override
  State<ProgressStrip> createState() => _ProgressStripState();
}

class _ProgressStripState extends State<ProgressStrip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(ProgressStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.indeterminate) {
      if (!_sweep.isAnimating) {
        unawaited(_sweep.repeat());
      }
    } else {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final track = CupertinoColors.separator.resolveFrom(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 6,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              children: [
                ColoredBox(color: track, child: const SizedBox.expand()),
                if (widget.indeterminate)
                  AnimatedBuilder(
                    animation: _sweep,
                    builder: (context, _) {
                      const segment = 0.3;
                      final left =
                          (width * (1 + segment)) * _sweep.value -
                          width * segment;
                      return Positioned(
                        left: left,
                        width: width * segment,
                        top: 0,
                        bottom: 0,
                        child: ColoredBox(color: widget.color),
                      );
                    },
                  )
                else
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    width: width * widget.fraction.clamp(0, 1),
                    height: 6,
                    color: widget.color,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
