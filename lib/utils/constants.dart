import 'package:flutter/material.dart';

class AppColors {
  // Primary Brand Colors (Deep Navy + Refined Teal Identity)
  static const primary = Color(0xFF0D9488); // Teal 600
  static const primaryDark = Color(0xFF0F766E); // Teal 700
  static const primaryLight = Color(0xFFF0FDFA); // Teal 50
  static const secondary = Color(0xFF0B192C); // Deep Navy
  static const secondaryLight = Color(0xFF132640); // Elevated Deep Navy

  // Accent & Functional
  static const accent = Color(0xFF14B8A6); // Teal 500
  static const accentSoft = Color(0xFFCCFBF1); // Teal 100
  static const navyMuted = Color(0xFF1D3557); // Slate Navy
  static const success = Color(0xFF059669); // Emerald 600
  static const successLight = Color(0xFFECFDF5);
  static const danger = Color(0xFFE11D48); // Rose 600
  static const dangerLight = Color(0xFFFFF1F2);
  static const warning = Color(0xFFD97706); // Amber 600
  static const warningLight = Color(0xFFFFFBEB);
  static const info = Color(0xFF0284C7); // Sky 600
  static const infoLight = Color(0xFFF0F9FF);

  // Backgrounds & Surfaces (Light Theme First)
  static const background = Color(0xFFF6F8FB); // Crisp Light Slate
  static const surface = Colors.white;
  static const surfaceSubtle = Color(0xFFF1F5F9); // Slate 100
  static const surfaceHover = Color(0xFFF8FAFC);
  static const cardBorder = Color(0xFFE5EAF2); // Soft Hairline Border
  static const borderStrong = Color(0xFFCBD5E1);

  // Text Hierarchy
  static const textPrimary = Color(0xFF0F172A); // Slate 900
  static const textSecondary = Color(0xFF475569); // Slate 600
  static const textMuted = Color(0xFF94A3B8); // Slate 400

  // Sidebar Specific (Deep Navy with Teal Accents)
  static const sidebarBg = Color(0xFF0B192C); // Deep Navy
  static const sidebarFooterBg = Color(0xFF081220); // Deeper Navy Footer
  static const sidebarActive = Color(0xFF14B8A6); // Teal Accent
  static const sidebarHover = Color(0xFF132640); // Navy Hover
  static const sidebarDivider = Color(0xFF1B2E4B); // Subtle Navy Divider
  static const sidebarText = Color(0xFFE2E8F0);
  static const sidebarTextMuted = Color(0xFF8FA3BF);

  // Stock Status
  static const stockNormal = Color(0xFF059669);
  static const stockLow = Color(0xFFD97706);
  static const stockOut = Color(0xFFE11D48);
  static const stockOver = Color(0xFF0284C7);
}

class AppStrings {
  static const appName = 'Salar Mobile';
  static const appSubtitle = 'Inventory & POS Management System';
  static const dbName = 'inventory.db';
  static const shopAddress = 'Main Commercial Center, Salar Mobile Plaza';
  static const shopPhone = '+92 300 0000000';
  static const currency = 'Rs';
}
