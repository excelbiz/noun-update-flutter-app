import 'package:flutter/material.dart';

import 'skin_theme.dart';

enum DisplayPreference {
  system('System default'),
  light('Light'),
  dark('Dark'),
  automatic('Automatic'),
  scheduled('Scheduled');

  const DisplayPreference(this.label);
  final String label;
}

enum GlassStyle {
  classic('Green Glass Classic', 0xff075c3b, 0xff8de6ae, 0xff138352, 0xff003c2b, 0xffe9bb53),
  emerald('Emerald Elite', 0xff006853, 0xff70f0cb, 0xff08816c, 0xff003a38, 0xff74e2bf),
  gold('Royal Gold', 0xff7a5200, 0xffffd372, 0xff896119, 0xff3c2a0d, 0xfff5ce72),
  midnight('Midnight Emerald', 0xff31594f, 0xff81cbb1, 0xff315851, 0xff101f21, 0xffa1d7c7),
  pearl('Pearl White', 0xff455e72, 0xffc9e6f8, 0xff55718b, 0xff2c3c4d, 0xffe4f2fb),
  sapphire('Sapphire Glass', 0xff1e52a0, 0xffa9cbff, 0xff326aba, 0xff152f65, 0xffacd2ff),
  amethyst('Amethyst Glass', 0xff684299, 0xffe0baff, 0xff7f4ca3, 0xff392252, 0xffead0ff),
  obsidian('Obsidian Black', 0xff434b5a, 0xffd0d8eb, 0xff485062, 0xff16191f, 0xffaebbd4),
  forest('Forest Luxury', 0xff4a612f, 0xffc6e69a, 0xff566c31, 0xff29361b, 0xffddb477);

  const GlassStyle(this.label, this.lightAccent, this.darkAccent, this.start, this.end, this.jewel);
  final String label;
  final int lightAccent, darkAccent, start, end, jewel;

  static GlassStyle fromLegacy(AppSkin skin) => switch (skin) {
    AppSkin.defaultNoun => classic,
    AppSkin.smartCampus || AppSkin.productivityDashboard => emerald,
    AppSkin.premiumDark => midnight,
    AppSkin.glassmorphism || AppSkin.futureTech => sapphire,
    AppSkin.studentFriendly || AppSkin.friendlyModern => amethyst,
    AppSkin.minimalAcademic => pearl,
    AppSkin.elegantEditorial => forest,
    AppSkin.boldPremium => gold,
  };
}

enum ScholarStyle {
  classic('Classic Scholar', 0xff477060, 0xff213e33, 0xffb5d5c0, Icons.school_outlined),
  emerald('Emerald Scholar', 0xff168269, 0xff064035, 0xff82e8c4, Icons.eco_outlined),
  gold('Gold Scholar', 0xff88601d, 0xff412b10, 0xffffd479, Icons.auto_awesome_outlined),
  midnight('Midnight Scholar', 0xff364d69, 0xff151e39, 0xffbdd4ff, Icons.nights_stay_outlined),
  minimalist('Minimalist', 0xff617075, 0xff273339, 0xffc9d8db, Icons.circle_outlined),
  elite('Academic Elite', 0xff71518a, 0xff362044, 0xffdfc0fc, Icons.menu_book_outlined);

  const ScholarStyle(this.label, this.start, this.end, this.frame, this.icon);
  final String label;
  final int start, end, frame;
  final IconData icon;
}
