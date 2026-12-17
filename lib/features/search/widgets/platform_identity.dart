import 'package:flutter/material.dart';

import '../../../core/models/enums.dart';

extension MusicSourceBrand on MusicSource {
  String get shortName => switch (this) {
    MusicSource.all => '全部',
    MusicSource.wy => '网易',
    MusicSource.am => 'AM',
    _ => label,
  };

  String get fullName => switch (this) {
    MusicSource.all => '全平台',
    MusicSource.wy => '网易云音乐',
    MusicSource.am => 'Apple Music',
    _ => '$label音乐',
  };

  Color? get brandColor => switch (this) {
    MusicSource.tx => const Color(0xFF00C568),
    MusicSource.wy => const Color(0xFFE53935),
    MusicSource.kg => const Color(0xFF0066FF),
    MusicSource.kw => const Color(0xFFFFC900),
    MusicSource.mg => const Color(0xFFF52879),
    MusicSource.qs => const Color(0xFF2BFF6A),
    MusicSource.am => const Color(0xFFFA243C),
    MusicSource.all => null,
  };
}

class MusicPlatformIcon extends StatelessWidget {
  const MusicPlatformIcon({super.key, required this.source, this.size = 20});

  final MusicSource source;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (source == MusicSource.all) {
      return Icon(
        Icons.public_rounded,
        size: size,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }
    if (source == MusicSource.am) {
      return Icon(
        Icons.apple,
        size: size,
        color: Theme.of(context).colorScheme.onSurface,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.2),
      child: Image.asset(
        'assets/platform_icons/${source.code}.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    );
  }
}
