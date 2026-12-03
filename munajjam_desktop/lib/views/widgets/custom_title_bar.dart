import 'dart:io';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import '../../core/server_manager.dart';
import '../../core/theme/app_theme.dart';
import 'exit_loading_dialog.dart';

class CustomTitleBar extends StatefulWidget {
  final String localeCode;

  const CustomTitleBar({super.key, this.localeCode = 'ar'});

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends State<CustomTitleBar> with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      windowManager.addListener(this);
      _checkMaximizedState();
    }
  }

  Future<void> _checkMaximizedState() async {
    try {
      final isMax = await windowManager.isMaximized();
      if (mounted) {
        setState(() {
          _isMaximized = isMax;
        });
      }
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    setState(() => _isMaximized = false);
  }

  @override
  void onWindowRestore() {
    setState(() => _isMaximized = false);
  }

  @override
  void dispose() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      windowManager.removeListener(this);
    }
    super.dispose();
  }

  void _handleMaximizeRestore() async {
    if (_isMaximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      return const SizedBox.shrink();
    }

    final isRTL = widget.localeCode == 'ar';
    final serverManager = ServerManager();

    // Standard Windows Window Control Buttons
    final windowControls = Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      children: [
        _WindowControlButton(
          icon: Icons.close_rounded,
          isClose: true,
          tooltip: 'إغلاق',
          onPressed: () {
            ExitLoadingDialog.show(context, localeCode: widget.localeCode);
          },
        ),
        _WindowControlButton(
          icon: _isMaximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
          iconSize: _isMaximized ? 12 : 14,
          tooltip: _isMaximized ? 'استعادة' : 'تكبير',
          onPressed: _handleMaximizeRestore,
        ),
        _WindowControlButton(
          icon: Icons.remove_rounded,
          tooltip: 'تصغير',
          onPressed: () => windowManager.minimize(),
        ),
      ],
    );

    // App Branding & Title Area
    final brandingArea = Row(
      textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
      children: [
        // App Icon Badge
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.primaryEmerald, AppColors.primaryTeal],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryEmerald.withValues(alpha: 0.3),
                blurRadius: 6,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.auto_awesome,
            color: Colors.white,
            size: 13,
          ),
        ),
        const SizedBox(width: 8),

        // Title
        Text(
          isRTL ? 'منجم - محرر التزمين القرآني الذكي' : 'Munajjam - Neural Quran Aligner',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(width: 8),

        // Version Badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: const Text(
            'v1.0.3',
            style: TextStyle(
              fontSize: 10,
              fontFamily: 'monospace',
              color: AppColors.textMuted,
            ),
          ),
        ),

        const SizedBox(width: 8),

        // On-Demand AI Server Toggle Button (Start / Starting / Stop)
        ValueListenableBuilder<bool>(
          valueListenable: serverManager.isOnlineNotifier,
          builder: (context, isOnline, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: serverManager.isStartingNotifier,
              builder: (context, isStarting, _) {
                final Color pillColor;
                final Color borderColor;
                final Color fgColor;
                final String label;
                final String tooltip;

                if (isOnline) {
                  pillColor = AppColors.primaryEmerald.withValues(alpha: 0.14);
                  borderColor = AppColors.primaryEmerald.withValues(alpha: 0.4);
                  fgColor = AppColors.primaryEmerald;
                  label = isRTL ? 'خادم التزمين نشط • إيقاف' : 'AI Server On • Stop';
                  tooltip = isRTL
                      ? 'خادم الذكاء الاصطناعي يعمل الآن — اضغط لإيقافه وتحرير الذاكرة'
                      : 'AI server is running — click to stop and free memory';
                } else if (isStarting) {
                  pillColor = AppColors.warningAmber.withValues(alpha: 0.14);
                  borderColor = AppColors.warningAmber.withValues(alpha: 0.4);
                  fgColor = AppColors.warningAmber;
                  label = isRTL ? 'جاري تشغيل الخادم...' : 'Starting AI Server...';
                  tooltip = isRTL
                      ? 'جاري تحميل نماذج الذكاء الاصطناعي في الذاكرة...'
                      : 'Loading AI models into memory...';
                } else {
                  pillColor = Colors.white.withValues(alpha: 0.05);
                  borderColor = AppColors.primaryEmerald.withValues(alpha: 0.45);
                  fgColor = AppColors.textPrimary;
                  label = isRTL ? 'تشغيل خادم التزمين' : 'Start AI Server';
                  tooltip = isRTL
                      ? 'الخادم متوقف لتوفير الموارد في وضع المراجعة — اضغط لتشغيله عند الحاجة للتزمين الآلي'
                      : 'Server is off to save RAM in review mode — click to start when aligning';
                }

                return Tooltip(
                  message: tooltip,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: isStarting
                          ? null
                          : () {
                              if (isOnline) {
                                serverManager.stopServer();
                              } else {
                                serverManager.initAndStartServer();
                              }
                            },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: pillColor,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isStarting)
                              SizedBox(
                                width: 10,
                                height: 10,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  valueColor: AlwaysStoppedAnimation<Color>(fgColor),
                                ),
                              )
                            else
                              Icon(
                                isOnline ? Icons.stop_circle_outlined : Icons.play_arrow_rounded,
                                size: 13,
                                color: isOnline ? fgColor : AppColors.primaryEmerald,
                              ),
                            const SizedBox(width: 4),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: fgColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );

    return Container(
      height: 38,
      decoration: const BoxDecoration(
        color: Color(0xFF0C1017),
        border: Border(
          bottom: BorderSide(color: AppColors.glassBorder, width: 1),
        ),
      ),
      child: Row(
        children: [
          // Drag Window Header
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (details) {
                windowManager.startDragging();
              },
              onDoubleTap: _handleMaximizeRestore,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: isRTL ? Alignment.centerRight : Alignment.centerLeft,
                child: brandingArea,
              ),
            ),
          ),

          // Window Controls
          windowControls,
        ],
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;
  final bool isClose;
  final double iconSize;

  const _WindowControlButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.isClose = false,
    this.iconSize = 14,
  });

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 44,
            height: 38,
            decoration: BoxDecoration(
              color: _isHovered
                  ? (widget.isClose ? const Color(0xFFE11D48) : Colors.white.withValues(alpha: 0.1))
                  : Colors.transparent,
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _isHovered && widget.isClose ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
