import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

class AvatarPreset {
  const AvatarPreset({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
  });

  final String id;
  final String label;
  final IconData icon;
  final Color color;

  String get token => 'preset:$id';
}

const List<AvatarPreset> kAvatarPresets = [
  AvatarPreset(
    id: 'eco',
    label: 'Eco Leaf',
    icon: Icons.eco_rounded,
    color: AppColors.forestGreen,
  ),
  AvatarPreset(
    id: 'store',
    label: 'Storefront',
    icon: Icons.storefront_rounded,
    color: Color(0xFF0277BD),
  ),
  AvatarPreset(
    id: 'inventory',
    label: 'Inventory',
    icon: Icons.inventory_2_rounded,
    color: Color(0xFF6A1B9A),
  ),
  AvatarPreset(
    id: 'audit',
    label: 'Auditor',
    icon: Icons.fact_check_rounded,
    color: Color(0xFFE65100),
  ),
  AvatarPreset(
    id: 'admin',
    label: 'Leadership',
    icon: Icons.admin_panel_settings_rounded,
    color: Color(0xFF00695C),
  ),
  AvatarPreset(
    id: 'person',
    label: 'Classic',
    icon: Icons.person_rounded,
    color: Color(0xFF37474F),
  ),
];

/// Renders a user's independent profile avatar supporting initials, curated
/// presets, base64 data URIs, and network image URLs.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.avatarUrl,
    this.radius = 20,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String name;
  final String? avatarUrl;
  final double radius;
  final Color? backgroundColor;
  final Color? foregroundColor;

  String _initials() {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    return parts.isEmpty ? 'U' : parts;
  }

  Uint8List? _tryDecodeDataUri(String raw) {
    if (!raw.startsWith('data:image/')) return null;
    final commaIdx = raw.indexOf(',');
    if (commaIdx < 0 || commaIdx + 1 >= raw.length) return null;
    try {
      return base64Decode(raw.substring(commaIdx + 1));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final raw = (avatarUrl ?? '').trim();
    final bg = backgroundColor ?? context.primaryBrand.withValues(alpha: 0.14);
    final fg = foregroundColor ?? context.primaryBrand;

    if (raw.startsWith('preset:')) {
      final key = raw.substring('preset:'.length);
      final preset =
          kAvatarPresets.where((p) => p.id == key).firstOrNull;
      if (preset != null) {
        return CircleAvatar(
          radius: radius,
          backgroundColor: preset.color.withValues(alpha: 0.16),
          child: Icon(
            preset.icon,
            size: radius * 1.05,
            color: preset.color,
          ),
        );
      }
    }

    final memoryBytes = _tryDecodeDataUri(raw);
    if (memoryBytes != null) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        backgroundImage: MemoryImage(memoryBytes),
      );
    }

    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        foregroundImage: NetworkImage(raw),
        onForegroundImageError: (_, _) {},
        child: Text(
          _initials(),
          style: TextStyle(
            fontSize: radius * 0.65,
            fontWeight: FontWeight.bold,
            color: fg,
          ),
        ),
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        _initials(),
        style: TextStyle(
          fontSize: radius * 0.65,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }
}
