import 'package:flutter/material.dart';

class AppColors {
  // Primary Brand Colors (Modern Indigo & Slate Navy)
  static const primary = Color(0xFF4F46E5); // Indigo 600
  static const primaryDark = Color(0xFF3730A3); // Indigo 800
  static const primaryLight = Color(0xFFEEF2FF); // Indigo 50
  static const secondary = Color(0xFF0F172A); // Slate 900
  static const secondaryLight = Color(0xFF1E293B); // Slate 800

  // Accent & Functional
  static const accent = Color(0xFF06B6D4); // Cyan 500
  static const success = Color(0xFF10B981); // Emerald 500
  static const successLight = Color(0xFFECFDF5);
  static const danger = Color(0xFFEF4444); // Rose 500
  static const dangerLight = Color(0xFFFEF2F2);
  static const warning = Color(0xFFF59E0B); // Amber 500
  static const warningLight = Color(0xFFFFFBEB);
  static const info = Color(0xFF3B82F6); // Blue 500
  static const infoLight = Color(0xFFEFF6FF);

  // Backgrounds & Surfaces
  static const background = Color(0xFFF8FAFC); // Slate 50
  static const surface = Colors.white;
  static const surfaceSubtle = Color(0xFFF1F5F9); // Slate 100
  static const cardBorder = Color(0xFFE2E8F0); // Slate 200

  // Text Hierarchy
  static const textPrimary = Color(0xFF0F172A); // Slate 900
  static const textSecondary = Color(0xFF475569); // Slate 600
  static const textMuted = Color(0xFF94A3B8); // Slate 400

  // Sidebar Specific
  static const sidebarBg = Color(0xFF0F172A); // Deep Slate
  static const sidebarActive = Color(0xFF4F46E5);
  static const sidebarHover = Color(0xFF1E293B);
  static const sidebarText = Color(0xFFE2E8F0);
  static const sidebarTextMuted = Color(0xFF94A3B8);

  // Stock Status
  static const stockNormal = Color(0xFF10B981);
  static const stockLow = Color(0xFFEF4444);
  static const stockOut = Color(0xFF64748B);
  static const stockOver = Color(0xFFF59E0B);
}

class AppStrings {
  static const appName = 'Salar Mobile';
  static const appSubtitle = 'Inventory & POS Management System';
  static const dbName = 'inventory.db';
  static const shopAddress = 'Main Commercial Center, Salar Mobile Plaza';
  static const shopPhone = '+92 300 0000000';
  static const currency = 'Rs';
}
