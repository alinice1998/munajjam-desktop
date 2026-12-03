import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../core/localization/app_locale.dart';
import '../core/theme/app_theme.dart';
import '../providers/alignment_provider.dart';
import '../services/audio_service.dart';
import 'widgets/ayah_list_view.dart';
import 'widgets/batch_alignment_modal.dart';
import 'widgets/config_modal.dart';
import 'widgets/custom_title_bar.dart';
import 'widgets/header_bar.dart';
import 'widgets/hybrid_alignment_modal.dart';
import 'widgets/karaoke_player.dart';
import 'widgets/surah_info_card.dart';
import 'widgets/waveform_editor.dart';

class QAScreen extends StatefulWidget {
  final VoidCallback? onLanguageToggle;
  final String currentLocale;

  const QAScreen({
    super.key,
    this.onLanguageToggle,
    this.currentLocale = 'ar',
  });

  @override
  State<QAScreen> createState() => _QAScreenState();
}

class _QAScreenState extends State<QAScreen> {
  final FocusNode _jumpAyahFocusNode = FocusNode();

  @override
  void dispose() {
    _jumpAyahFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alignProvider = context.watch<AlignmentProvider>();
    final isRTL = widget.currentLocale == 'ar';
    final hasSegments = alignProvider.segments.isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;

          final isCtrl = HardwareKeyboard.instance.isControlPressed;

          // Ctrl+S: Direct Save In-Place (works even when focus is inside a text field!)
          if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyS) {
            if (alignProvider.segments.isNotEmpty) {
              HeaderBar.handleQuickSave(context, alignProvider);
            }
            return KeyEventResult.handled;
          }

          // Ctrl+G: Focus Jump-to-Ayah box immediately
          if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyG) {
            if (alignProvider.segments.isNotEmpty) {
              _jumpAyahFocusNode.requestFocus();
            }
            return KeyEventResult.handled;
          }

          final primaryFocus = FocusManager.instance.primaryFocus;
          if (primaryFocus?.context?.widget is EditableText) {
            return KeyEventResult.ignored;
          }

          if (event.logicalKey == LogicalKeyboardKey.space) {
            AudioService().togglePlay();
            return KeyEventResult.handled;
          } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            alignProvider.navigatePrevious();
            return KeyEventResult.handled;
          } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
            alignProvider.navigateNext();
            return KeyEventResult.handled;
          } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            alignProvider.stepBackward();
            return KeyEventResult.handled;
          } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            alignProvider.stepForward();
            return KeyEventResult.handled;
          }

          return KeyEventResult.ignored;
        },
        child: Directionality(
          textDirection: isRTL ? TextDirection.rtl : TextDirection.ltr,
          child: Column(
            children: [
              // 0. Window Custom Title Bar
              CustomTitleBar(localeCode: widget.currentLocale),

              // 1. Top Header Bar
              HeaderBar(
                onLanguageToggle: widget.onLanguageToggle,
                currentLocale: widget.currentLocale,
              ),

              // 2. Main Content
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1440),
                      child: !hasSegments
                          ? _buildWelcomeState(context)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Surah Info Header Card + Quick Khatma Surah Switcher
                                SurahInfoCard(localeCode: widget.currentLocale),
                                const SizedBox(height: 14),

                                // Interactive Multi-Level Waveform Editor
                                WaveformEditor(localeCode: widget.currentLocale),
                                const SizedBox(height: 16),

                                // 2-Column Section: Karaoke Quran Player & Ayah List
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    if (constraints.maxWidth > 900) {
                                      return Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: KaraokePlayer(localeCode: widget.currentLocale),
                                          ),
                                          const SizedBox(width: 18),
                                          Expanded(
                                            child: AyahListView(
                                              localeCode: widget.currentLocale,
                                              jumpFocusNode: _jumpAyahFocusNode,
                                            ),
                                          ),
                                        ],
                                      );
                                    } else {
                                      return Column(
                                        children: [
                                          KaraokePlayer(localeCode: widget.currentLocale),
                                          const SizedBox(height: 16),
                                          AyahListView(
                                            localeCode: widget.currentLocale,
                                            jumpFocusNode: _jumpAyahFocusNode,
                                          ),
                                        ],
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeState(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 50),
      padding: const EdgeInsets.all(36),
      constraints: const BoxConstraints(maxWidth: 640),
      decoration: BoxDecoration(
        color: AppColors.glassCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.glassBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppColors.primaryEmerald.withValues(alpha: 0.2),
                  AppColors.primaryTeal.withValues(alpha: 0.1),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.primaryEmerald.withValues(alpha: 0.3)),
            ),
            child: const Icon(Icons.auto_awesome, color: AppColors.primaryEmerald, size: 36),
          ),
          const SizedBox(height: 20),
          Text(
            AppLocale.get(context, 'welcomeTitle', localeCode: widget.currentLocale),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            AppLocale.get(context, 'welcomeDesc', localeCode: widget.currentLocale),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 26),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: () => HybridAlignmentModal.show(context, localeCode: widget.currentLocale),
                icon: const Icon(Icons.cloud_upload_outlined, color: Colors.white, size: 18),
                label: Text(
                  AppLocale.get(context, 'uploadAndAlign', localeCode: widget.currentLocale),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryEmerald,
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => BatchAlignmentModal.show(context, localeCode: widget.currentLocale),
                icon: const Icon(Icons.playlist_play_rounded, color: Colors.white, size: 19),
                label: Text(
                  AppLocale.get(context, 'batchAlignment', localeCode: widget.currentLocale),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (ctx) => ConfigModal(localeCode: widget.currentLocale),
                  );
                },
                icon: const Icon(Icons.tune_rounded, color: AppColors.textSecondary, size: 18),
                label: Text(
                  AppLocale.get(context, 'options', localeCode: widget.currentLocale),
                  style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.glassBorder),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
