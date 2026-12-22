import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/crash_reporter.dart';
import '../../core/version.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';

/// Version, what the engine includes (and doesn't yet), open-source licences,
/// logs and a problem report. Used on the Hub's About page and in the
/// editor's About dialog.
class AboutEmberContent extends StatelessWidget {
  const AboutEmberContent({super.key});

  /// What exists today. Keep every line true.
  static const List<(String, String)> features = [
    ('Editor', 'Scenes, hierarchy, inspector, undo/redo, tile painting, autosave and crash recovery'),
    ('2D', 'Sprites and sprite sheets, animator, tilemaps, parallax, Camera 2D with zoom and shake, particles, Line 2D'),
    ('Physics', 'Rigid bodies (Box2D: stacking, joints, impacts, explosions), platformer and top-down controllers'),
    ('Gameplay', 'Health and combat, monster AI with pathfinding, doors and levels, dialogue, UI buttons, bars and text, saving'),
    ('Scripting', 'Ember Script: a Dart-like language with live reload, autocomplete, error markers and an API reference'),
    ('Audio', 'Sound effects and music, built-in procedural sounds, 2D/3D positional panning'),
    ('3D (basic)', 'Primitive meshes, lights, materials, first-person controller; objects are depth-sorted, no shadows'),
    ('Export', 'Windows, web and Android (APK)'),
  ];

  static const List<String> notYet = [
    'macOS, Linux and iOS export',
    'Shadows and a true 3D depth buffer',
    'Gamepad input',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [EmberTheme.accentFlame, EmberTheme.accentEmber],
                ),
                borderRadius: BorderRadius.circular(EmberTheme.radiusMd + 2),
              ),
              child: const Icon(
                Icons.local_fire_department_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        EmberVersion.productName,
                        style: const TextStyle(
                          color: EmberTheme.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: EmberTheme.accentEmber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: EmberTheme.accentEmber.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Version ${EmberVersion.version}',
                          key: const ValueKey('about-version'),
                          style: EmberTheme.monoSmallStyle.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: EmberTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    EmberVersion.copyright,
                    key: ValueKey('about-copyright'),
                    style: TextStyle(color: EmberTheme.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'A 2D-first game engine and editor built with Flutter. Make a game in the editor, script it in Ember Script, '
          'and export it as a Windows program, a web page or an Android app.',
          style: TextStyle(color: EmberTheme.textSecondary, fontSize: 12, height: 1.55),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Text(
              "WHAT'S INCLUDED",
              style: EmberTheme.labelStyle.copyWith(
                color: EmberTheme.textSecondary,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(width: 8),
            EmberPillBadge(
              label: '${features.length}',
              color: EmberTheme.accentGreen,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceInput,
            borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
            border: Border.all(color: EmberTheme.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (title, desc) in features)
                _row(Icons.check_circle_rounded, EmberTheme.accentGreen, title, desc),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'NOT AVAILABLE YET',
          style: EmberTheme.labelStyle.copyWith(
            color: EmberTheme.textSecondary,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceInput,
            borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
            border: Border.all(color: EmberTheme.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in notYet)
                _row(Icons.schedule_rounded, EmberTheme.textMuted, item, ''),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _actionButton(
              key: const ValueKey('about-licenses'),
              icon: Icons.gavel_rounded,
              label: 'Open-source licences',
              onPressed: () => showLicensePage(
                context: context,
                applicationName: EmberVersion.productName,
                applicationVersion: EmberVersion.version,
                applicationLegalese:
                    '${EmberVersion.copyright}\nBuilt with Flutter, Flame, forge2d and other open-source packages listed here.',
              ),
            ),
            if (!kIsWeb && CrashReporter.logDirectory != null)
              _actionButton(
                icon: Icons.folder_open_rounded,
                label: 'Open log folder',
                onPressed: CrashReporter.openLogFolder,
              ),
            _actionButton(
              key: const ValueKey('about-report'),
              icon: Icons.copy_rounded,
              label: 'Copy problem report',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: CrashReporter.problemReport()));
                if (context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Problem report copied: paste it into your support message. It contains no project files.',
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  static Widget _actionButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) =>
      OutlinedButton.icon(
        key: key,
        style: OutlinedButton.styleFrom(
          foregroundColor: EmberTheme.textPrimary,
          backgroundColor: EmberTheme.surfaceCard,
          side: const BorderSide(color: EmberTheme.borderMedium),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
          ),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 14, color: EmberTheme.textSecondary),
        label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500)),
      );

  static Widget _row(IconData icon, Color color, String title, String desc) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, color: color, size: 14),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: desc.isEmpty ? title : '$title: ',
                    style: const TextStyle(
                      color: EmberTheme.textPrimary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                  if (desc.isNotEmpty)
                    TextSpan(
                      text: desc,
                      style: const TextStyle(
                        color: EmberTheme.textSecondary,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ),
      );
}

/// The About dialog (editor top bar / command palette).
class AboutEmberDialog {
  static void show(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EmberTheme.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
          side: const BorderSide(color: EmberTheme.borderMedium),
        ),
        contentPadding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
        content: const SizedBox(
          width: 560,
          child: SingleChildScrollView(child: AboutEmberContent()),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
