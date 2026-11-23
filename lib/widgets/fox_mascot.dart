import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/app_state.dart';
import '../core/models/ai_persona.dart';

/// 小狐狸's expressions.
enum FoxMood {
  /// Half-closed eyes and a cat smile: teasing, pleased with herself.
  smug,

  /// Eyes closed in a smile, mouth open.
  happy,

  /// Soft eyes, small smile: used whenever the topic is the user's wellbeing.
  gentle,
}

/// 小狐狸, the fox shrine messenger. Original chibi art drawn by Codex for
/// this app (masters and provenance in design/fox).
class FoxMascot extends StatelessWidget {
  const FoxMascot({super.key, this.size = 96, this.mood = FoxMood.smug});

  final double size;
  final FoxMood mood;

  static String assetFor(FoxMood mood) => 'assets/fox/fox_${mood.name}.png';

  @override
  Widget build(BuildContext context) => Image.asset(
    assetFor(mood),
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

/// The app icon (rounded square), for title bars and the about card.
class FoxLogo extends StatelessWidget {
  const FoxLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/fox/icon.png',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

/// The assistant's avatar as chosen in 「AI 人設」: 小狐狸, the user's own
/// picture, or nothing.
class PersonaAvatar extends StatelessWidget {
  const PersonaAvatar({super.key, this.size = 72, this.mood = FoxMood.smug});

  final double size;
  final FoxMood mood;

  static AiPersona of(BuildContext context) {
    try {
      return context.select<AppState, AiPersona>((s) => s.settings.persona);
    } on ProviderNotFoundException {
      return AiPersona.defaults;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = of(context);
    final image = p.avatarImage;
    return switch (p.avatar) {
      AvatarKind.none => const SizedBox.shrink(),
      AvatarKind.image when image != null => SizedBox.square(
        dimension: size,
        child: Center(
          child: ClipOval(
            child: Image.memory(
              image,
              width: size * 0.86,
              height: size * 0.86,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => FoxMascot(size: size, mood: mood),
            ),
          ),
        ),
      ),
      _ => FoxMascot(size: size, mood: mood),
    };
  }
}

/// The mascot with a speech bubble.
class FoxSays extends StatelessWidget {
  const FoxSays({super.key, required this.text, this.mood = FoxMood.smug, this.size = 72});

  final String text;
  final FoxMood mood;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final dark = t.brightness == Brightness.dark;
    final bubble = dark ? const Color(0xFF47293A) : const Color(0xFFFFE6EE);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        PersonaAvatar(size: size, mood: mood),
        const SizedBox(width: 4),
        Flexible(
          child: Container(
            margin: EdgeInsets.only(bottom: size * 0.2),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bubble,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomRight: Radius.circular(18),
                bottomLeft: Radius.circular(4),
              ),
            ),
            child: Text(
              text,
              style: t.textTheme.bodyMedium?.copyWith(
                color: t.colorScheme.onSurface,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
