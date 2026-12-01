import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../database/settings_repository.dart';
import '../utils/constants.dart';

class ShopProfileService extends ChangeNotifier {
  static final ShopProfileService _instance = ShopProfileService._internal();
  factory ShopProfileService() => _instance;
  ShopProfileService._internal();

  final SettingsRepository _repo = SettingsRepository();

  String _shopName = AppStrings.appName;
  String _shopTagline = 'POS & Inventory Management System';
  String _shopAddress = AppStrings.shopAddress;
  String _shopPhone = AppStrings.shopPhone;
  String? _logoBase64;
  Uint8List? _logoBytes;
  bool _isInitialized = false;

  String get shopName => _shopName;
  String get shopTagline => _shopTagline;
  String get shopAddress => _shopAddress;
  String get shopPhone => _shopPhone;
  String? get logoBase64 => _logoBase64;
  Uint8List? get logoBytes => _logoBytes;
  bool get hasLogo => _logoBytes != null && _logoBytes!.isNotEmpty;
  bool get isInitialized => _isInitialized;

  /// Generate 1-2 character initials for fallback badge (e.g. "SM")
  String get initials {
    final trimmed = _shopName.trim();
    if (trimmed.isEmpty) return "SM";
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      final first = parts[0].isNotEmpty ? parts[0][0] : '';
      final second = parts[1].isNotEmpty ? parts[1][0] : '';
      return (first + second).toUpperCase();
    } else {
      return trimmed.length >= 2
          ? trimmed.substring(0, 2).toUpperCase()
          : trimmed.toUpperCase();
    }
  }

  /// Initialize and load profile from SQLite database
  Future<void> init() async {
    try {
      final settings = await _repo.getAllSettings();
      if (settings.isNotEmpty) {
        if (settings.containsKey(SettingsRepository.keyShopName) &&
            settings[SettingsRepository.keyShopName]!.trim().isNotEmpty) {
          _shopName = settings[SettingsRepository.keyShopName]!;
        }
        if (settings.containsKey(SettingsRepository.keyShopTagline)) {
          _shopTagline = settings[SettingsRepository.keyShopTagline]!;
        }
        if (settings.containsKey(SettingsRepository.keyShopAddress)) {
          _shopAddress = settings[SettingsRepository.keyShopAddress]!;
        }
        if (settings.containsKey(SettingsRepository.keyShopPhone)) {
          _shopPhone = settings[SettingsRepository.keyShopPhone]!;
        }
        if (settings.containsKey(SettingsRepository.keyShopLogo) &&
            settings[SettingsRepository.keyShopLogo]!.trim().isNotEmpty) {
          _logoBase64 = settings[SettingsRepository.keyShopLogo]!;
          try {
            _logoBytes = base64Decode(_logoBase64!);
          } catch (e) {
            print("⚠️ Error decoding logo base64: $e");
            _logoBytes = null;
          }
        }
      } else {
        // Save initial default settings to SQLite database
        await _repo.setMultipleSettings({
          SettingsRepository.keyShopName: _shopName,
          SettingsRepository.keyShopTagline: _shopTagline,
          SettingsRepository.keyShopAddress: _shopAddress,
          SettingsRepository.keyShopPhone: _shopPhone,
          SettingsRepository.keyShopLogo: '',
        });
      }
      _isInitialized = true;
      notifyListeners();
    } catch (e) {
      print("❌ Error initializing ShopProfileService: $e");
    }
  }

  /// Save profile changes permanently to database
  Future<void> updateProfile({
    required String name,
    required String tagline,
    required String address,
    required String phone,
    String? logoBase64Data,
    bool clearLogo = false,
  }) async {
    _shopName = name.trim().isEmpty ? AppStrings.appName : name.trim();
    _shopTagline = tagline.trim();
    _shopAddress = address.trim();
    _shopPhone = phone.trim();

    if (clearLogo) {
      _logoBase64 = null;
      _logoBytes = null;
    } else if (logoBase64Data != null) {
      _logoBase64 = logoBase64Data;
      try {
        _logoBytes = base64Decode(logoBase64Data);
      } catch (e) {
        print("⚠️ Error decoding logo: $e");
      }
    }

    // Persist to database
    await _repo.setMultipleSettings({
      SettingsRepository.keyShopName: _shopName,
      SettingsRepository.keyShopTagline: _shopTagline,
      SettingsRepository.keyShopAddress: _shopAddress,
      SettingsRepository.keyShopPhone: _shopPhone,
      SettingsRepository.keyShopLogo: _logoBase64 ?? '',
    });

    notifyListeners();
  }

  /// Pick an image file from the computer and store as logo
  Future<bool> pickAndSetLogo() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );

      if (file != null) {
        Uint8List bytes = await file.xFile.readAsBytes();

        if (bytes.isNotEmpty) {
          final base64String = base64Encode(bytes);
          _logoBase64 = base64String;
          _logoBytes = bytes;

          // Save to database
          await _repo.setSetting(SettingsRepository.keyShopLogo, base64String);
          notifyListeners();
          return true;
        }
      }
    } catch (e) {
      print("❌ Error picking logo file: $e");
    }
    return false;
  }

  /// Set logo from raw bytes
  Future<void> setLogoBytes(Uint8List bytes) async {
    final base64String = base64Encode(bytes);
    _logoBase64 = base64String;
    _logoBytes = bytes;
    await _repo.setSetting(SettingsRepository.keyShopLogo, base64String);
    notifyListeners();
  }

  /// Remove custom logo and restore initials badge
  Future<void> removeLogo() async {
    _logoBase64 = null;
    _logoBytes = null;
    await _repo.setSetting(SettingsRepository.keyShopLogo, '');
    notifyListeners();
  }

  /// Restore in-memory and persisted shop profile fields back to defaults
  Future<void> resetToDefaults() async {
    _shopName = AppStrings.appName;
    _shopTagline = 'POS & Inventory Management System';
    _shopAddress = AppStrings.shopAddress;
    _shopPhone = AppStrings.shopPhone;
    _logoBase64 = null;
    _logoBytes = null;
    _isInitialized = false;
    await init();
  }

  /// Widget helper to render the brand logo or initials badge anywhere
  Widget buildLogoWidget({
    double size = 44,
    double borderRadius = 12,
    BoxShadow? shadow,
  }) {
    if (hasLogo && _logoBytes != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.25),
            width: 1.5,
          ),
          boxShadow: shadow != null ? [shadow] : null,
          color: Colors.white,
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(
          _logoBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              _buildInitialsFallback(size, borderRadius, shadow: shadow),
        ),
      );
    }

    return _buildInitialsFallback(size, borderRadius, shadow: shadow);
  }

  Widget _buildInitialsFallback(
    double size,
    double borderRadius, {
    BoxShadow? shadow,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: shadow != null ? [shadow] : null,
      ),
      child: Center(
        child: Text(
          initials,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: size * 0.42,
            letterSpacing: 1.0,
          ),
        ),
      ),
    );
  }
}
