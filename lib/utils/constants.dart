import 'package:flutter/material.dart';

class AppColors {
  // Primary Brand Colors (Deep Navy + Royal Blue + Electric Cyan Identity)
  static const primary = Color(0xFF2563EB); // Royal Blue
  static const primaryDark = Color(0xFF1D4ED8); // Deep Royal Blue
  static const primaryLight = Color(0xFFEFF6FF); // Soft Royal Tint
  static const secondary = Color(0xFF0B1728); // Deep Navy
  static const secondaryLight = Color(0xFF13233C); // Elevated Deep Navy

  // Accent & Functional
  static const accent = Color(0xFF38BDF8); // Electric Cyan
  static const accentSoft = Color(0xFFBAE6FD); // Soft Cyan Highlight
  static const navyMuted = Color(0xFF1E3A5F); // Slate Navy
  static const success = Color(0xFF059669); // Emerald 600 (Semantic Success)
  static const successLight = Color(0xFFECFDF5);
  static const danger = Color(0xFFE11D48); // Rose 600 (Semantic Error)
  static const dangerLight = Color(0xFFFFF1F2);
  static const warning = Color(0xFFD97706); // Amber 600 (Semantic Warning)
  static const warningLight = Color(0xFFFFFBEB);
  static const info = Color(0xFF0284C7); // Sky 600
  static const infoLight = Color(0xFFF0F9FF);

  // Backgrounds & Surfaces (Light Theme First)
  static const background = Color(0xFFF5F7FB); // Main Light Background
  static const surface = Colors.white; // Pure White Cards & Dialogs
  static const surfaceSubtle = Color(0xFFF1F5F9); // Slate 100
  static const surfaceHover = Color(0xFFF8FAFC);
  static const cardBorder = Color(0xFFE2E8F0); // Soft Hairline Border
  static const borderStrong = Color(0xFFCBD5E1);

  // Text Hierarchy
  static const textPrimary = Color(0xFF0F172A); // Slate 900
  static const textSecondary = Color(0xFF475569); // Slate 600
  static const textMuted = Color(0xFF94A3B8); // Slate 400

  // Sidebar Specific (Deep Navy with Royal Blue & Electric Cyan Accents)
  static const sidebarBg = Color(0xFF0B1728); // Deep Navy
  static const sidebarFooterBg = Color(0xFF08111E); // Deeper Navy Footer
  static const sidebarActive = Color(0xFF2563EB); // Royal Blue Active
  static const sidebarHover = Color(0xFF142540); // Navy Hover
  static const sidebarDivider = Color(0xFF1B2E4B); // Subtle Navy Divider
  static const sidebarText = Color(0xFFE2E8F0);
  static const sidebarTextMuted = Color(0xFF8FA3BF);

  // Stock Status
  static const stockNormal = Color(0xFF059669);
  static const stockLow = Color(0xFFD97706);
  static const stockOut = Color(0xFFE11D48);
  static const stockOver = Color(0xFF2563EB);
}

class AppStrings {
  static const appName = 'Salar Mobile';
  static const appSubtitle = 'Inventory & POS Management System';
  static const dbName = 'inventory.db';
  static const shopAddress = 'Main Commercial Center, Salar Mobile Plaza';
  static const shopPhone = '+92 300 0000000';
  static const currency = 'Rs';
}
