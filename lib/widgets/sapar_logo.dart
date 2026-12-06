import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Тема знака: дневная (бирюза + солнце) или ночная (тёмно-синий + луна).
enum SaparLogoTheme { day, night }

/// Форма подложки знака.
enum SaparLogoShape {
  /// Скруглённый квадрат (как иконка приложения).
  squircle,

  /// Круг с золотым кольцом (эмблема).
  circle,
}

/// Фирменный знак Sapar — горы и солнце/луна.
///
/// Рисуется из inline-SVG (как и остальные иконки проекта, см. [AppIcon]),
/// поэтому масштабируется без потерь и не требует регистрации ассетов.
///
/// Примеры:
/// ```dart
/// const SaparLogo(size: 96);                               // день, квадрат
/// const SaparLogo(size: 72, theme: SaparLogoTheme.night);  // ночь
/// const SaparLogo(size: 120, shape: SaparLogoShape.circle);// круглая эмблема
/// SaparLogo(size: 64, theme: SaparLogo.themeOf(context));  // по теме приложения
/// ```
class SaparLogo extends StatelessWidget {
  const SaparLogo({
    super.key,
    this.size = 96,
    this.theme = SaparLogoTheme.day,
    this.shape = SaparLogoShape.squircle,
    this.goldRing = true,
  });

  final double size;
  final SaparLogoTheme theme;
  final SaparLogoShape shape;

  /// Золотое кольцо вокруг круглой эмблемы. На [SaparLogoShape.squircle]
  /// игнорируется.
  final bool goldRing;

  /// Бирюзовый основной цвет бренда.
  static const Color brand = Color(0xFF0F6E56);

  /// Тёмно-синий фон ночной темы.
  static const Color night = Color(0xFF16224A);

  /// Золотой акцент.
  static const Color gold = Color(0xFFE6C06A);

  /// Подбирает тему знака под яркость текущей темы приложения.
  static SaparLogoTheme themeOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? SaparLogoTheme.night
          : SaparLogoTheme.day;

  @override
  Widget build(BuildContext context) {
    final picture = SvgPicture.string(
      theme == SaparLogoTheme.day ? _daySvg : _nightSvg,
      width: size,
      height: size,
      fit: BoxFit.cover,
    );

    if (shape == SaparLogoShape.circle) {
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipOval(child: picture),
            if (goldRing)
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: gold, width: size * 0.02),
                ),
              ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: SizedBox(width: size, height: size, child: picture),
    );
  }

  /// Дневной знак: горы со снежной вершиной и солнце на бирюзовом фоне.
  static const String _daySvg = '''
<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#159075"/><stop offset="1" stop-color="#0A4C3B"/>
</linearGradient></defs>
<rect width="100" height="100" fill="url(#sky)"/>
<circle cx="52" cy="28" r="16" fill="#FFD98A" fill-opacity="0.35"/>
<circle cx="52" cy="28" r="11" fill="#FFC24B"/>
<path d="M16 18 q3 -3.2 6 0 q3 -3.2 6 0" fill="none" stroke="#DCEAE4" stroke-width="1.1" stroke-linecap="round"/>
<path d="M74 15 q2.6 -2.8 5.2 0 q2.6 -2.8 5.2 0" fill="none" stroke="#DCEAE4" stroke-width="1" stroke-linecap="round"/>
<polygon points="4,78 24,46 44,78" fill="#79C2AC"/>
<polygon points="8,78 40,26 72,78" fill="#CFEADF"/>
<polygon points="40,26 34,35 36,40 38,36 40,41 42,36 44,40 46,35" fill="#FFFFFF"/>
<polygon points="44,78 66,42 88,78" fill="#15886A"/>
</svg>''';

  /// Ночной знак: сине-стальные горы со снегом, луна и звёзды на тёмно-синем.
  static const String _nightSvg = '''
<svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
<rect width="100" height="100" fill="#16224A"/>
<circle cx="54" cy="26" r="10" fill="#EEF1FB"/>
<circle cx="48" cy="22" r="10" fill="#16224A"/>
<circle cx="20" cy="24" r="1.5" fill="#EEF1FB"/>
<circle cx="82" cy="20" r="1.2" fill="#EEF1FB"/>
<circle cx="70" cy="14" r="1" fill="#EEF1FB"/>
<polygon points="4,78 24,46 44,78" fill="#3C4A7E"/>
<polygon points="8,78 40,26 72,78" fill="#5B6B9E"/>
<polygon points="40,26 34,35 36,40 38,36 40,41 42,36 44,40 46,35" fill="#E4E9FA"/>
<polygon points="44,78 66,42 88,78" fill="#27315C"/>
</svg>''';
}
