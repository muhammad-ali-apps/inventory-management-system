import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../database/settings_repository.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';

class BusinessProfileScreen extends StatefulWidget {
  const BusinessProfileScreen({super.key});

  @override
  State<BusinessProfileScreen> createState() => _BusinessProfileScreenState();
}

class _BusinessProfileScreenState extends State<BusinessProfileScreen> {
  static const String _keyOwnerName = 'owner_name';
  static const String _keyBusinessEmail = 'business_email';
  static const String _keyBusinessType = 'business_type';
  static const String _keyProfileCreated = 'profile_created';

  static const List<String> _businessTypes = [
    'Retail Shop / General Store',
    'Mobile & Electronics Shop',
    'E-Commerce Store',
    'Showroom / Dealership',
    'Restaurant / Cafe',
    'Supermarket / Mart',
    'Pharmacy / Medical Store',
    'Clothing & Apparel',
    'Wholesale & Distribution',
    'Hardware & Building Materials',
    'Auto Parts & Workshop',
    'Bakery & Confectionery',
    'Cosmetics & Beauty Store',
    'Stationery & Bookshop',
    'Jewelry & Watch Store',
    'Furniture & Home Decor',
    'Agriculture & Agro Store',
    'Manufacturing & Factory',
    'Services & Agency',
    'Other',
  ];

  final _formKey = GlobalKey<FormState>();
  final SettingsRepository _settingsRepo = SettingsRepository();

  final TextEditingController _ownerController = TextEditingController();
  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();

  String? _selectedBusinessType;
  Uint8List? _logoBytes;
  String? _logoBase64;
  bool _clearExistingLogo = false;

  bool _isAgreed = false;
  bool _showAgreeError = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadExistingProfileIfAny();
  }

  @override
  void dispose() {
    _ownerController.dispose();
    _businessNameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _loadExistingProfileIfAny() async {
    try {
      final settings = await _settingsRepo.getAllSettings();
      final profile = ShopProfileService();
      if (!mounted) return;

      final savedOwner = settings[_keyOwnerName]?.trim() ?? '';
      final savedEmail = settings[_keyBusinessEmail]?.trim() ?? '';
      final savedType = settings[_keyBusinessType]?.trim() ?? '';
      final alreadyCreated = settings[_keyProfileCreated] == 'true';

      setState(() {
        if (savedOwner.isNotEmpty) {
          _ownerController.text = savedOwner;
        }
        if (alreadyCreated && profile.shopName.isNotEmpty) {
          _businessNameController.text = profile.shopName;
        }
        if (savedEmail.isNotEmpty) {
          _emailController.text = savedEmail;
        }
        if (savedType.isNotEmpty && _businessTypes.contains(savedType)) {
          _selectedBusinessType = savedType;
        }
        if (profile.hasLogo && profile.logoBytes != null) {
          _logoBytes = profile.logoBytes;
          _logoBase64 = profile.logoBase64;
        }
      });
    } catch (_) {
      // Keep fields clean if reading settings fails
    }
  }

  Future<void> _pickLogo() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );
      if (file == null) return;

      final bytes = await file.xFile.readAsBytes();
      if (bytes.isEmpty || !mounted) return;

      setState(() {
        _logoBytes = bytes;
        _logoBase64 = base64Encode(bytes);
        _clearExistingLogo = false;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not select logo image: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  void _removeLogo() {
    setState(() {
      _logoBytes = null;
      _logoBase64 = null;
      _clearExistingLogo = true;
    });
  }

  Future<void> _submitProfile() async {
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!_isAgreed) {
      setState(() => _showAgreeError = true);
    }
    if (!formValid || !_isAgreed) return;

    setState(() => _isSubmitting = true);

    try {
      final ownerName = _ownerController.text.trim();
      final businessName = _businessNameController.text.trim();
      final businessEmail = _emailController.text.trim();
      final businessType =
          _selectedBusinessType ?? 'Retail Shop / General Store';

      final profile = ShopProfileService();
      await profile.updateProfile(
        name: businessName,
        tagline: businessType,
        address: profile.shopAddress,
        phone: profile.shopPhone,
        logoBase64Data: _logoBase64,
        clearLogo: _clearExistingLogo,
      );

      await _settingsRepo.setMultipleSettings({
        _keyOwnerName: ownerName,
        _keyBusinessEmail: businessEmail,
        _keyBusinessType: businessType,
        _keyProfileCreated: 'true',
      });

      if (!mounted) return;
      Navigator.pushReplacementNamed(context, '/');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save business profile: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final bool isWide = constraints.maxWidth >= 880;

          if (isWide) {
            return Row(
              children: [
                SizedBox(
                  width: (constraints.maxWidth * 0.38).clamp(320.0, 440.0),
                  child: _buildBrandSidebar(),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 28,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 490),
                        child: _buildFormCard(),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          return SingleChildScrollView(
            child: Column(
              children: [
                _buildCompactMobileHeader(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: _buildFormCard(),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBrandSidebar() {
    return Container(
      height: double.infinity,
      color: AppColors.sidebarBg,
      padding: const EdgeInsets.fromLTRB(36, 40, 36, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top workspace mark
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.inventory_2_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Inventory & POS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                    ),
                  ),
                  Text(
                    'Desktop Management Suite',
                    style: TextStyle(
                      color: AppColors.sidebarTextMuted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ],
          ),

          const Spacer(),

          // Main heading
          Container(
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Set up your\nbusiness profile',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 1.22,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Add your store logo and basic details once. Your name and logo will show up on the dashboard, sales invoices, and printed receipts.',
            style: TextStyle(
              color: AppColors.sidebarTextMuted,
              fontSize: 13.5,
              height: 1.55,
            ),
          ),

          const SizedBox(height: 32),
          const Divider(color: AppColors.sidebarDivider, height: 1),
          const SizedBox(height: 22),

          _buildInfoRow(
            Icons.receipt_long_outlined,
            'Automatic invoice branding',
            'Your logo and business name sync straight to PDF receipts.',
          ),
          const SizedBox(height: 16),
          _buildInfoRow(
            Icons.storage_outlined,
            'Saved offline on this device',
            'Stored locally in SQLite with no external account needed.',
          ),
          const SizedBox(height: 16),
          _buildInfoRow(
            Icons.tune_outlined,
            'Update anytime later',
            'Change your logo or store info anytime from Store Settings.',
          ),

          const Spacer(),

          const Text(
            'Offline SQLite • v1.0',
            style: TextStyle(color: AppColors.sidebarTextMuted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.sidebarHover,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.sidebarDivider),
          ),
          child: Icon(icon, size: 15, color: AppColors.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: AppColors.sidebarTextMuted,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactMobileHeader() {
    return Container(
      width: double.infinity,
      color: AppColors.sidebarBg,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      child: const SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.inventory_2_rounded,
                  color: AppColors.accent,
                  size: 22,
                ),
                SizedBox(width: 8),
                Text(
                  'Inventory & POS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            SizedBox(height: 10),
            Text(
              'Set up your business profile',
              style: TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Add your logo and details to get started with your dashboard.',
              style: TextStyle(
                color: AppColors.sidebarTextMuted,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormCard() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: AppColors.secondary.withValues(alpha: 0.045),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Business Profile',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Enter your store information below to continue to your workspace.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),

            const SizedBox(height: 22),

            // Top: Business Logo Picker (from laptop or mobile)
            _buildLogoUploader(),

            const SizedBox(height: 20),

            // Field 1: Business Owner Name
            _buildFieldLabel('Business Owner Name'),
            const SizedBox(height: 6),
            TextFormField(
              controller: _ownerController,
              textInputAction: TextInputAction.next,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                hintText: 'Enter owner full name',
                prefixIcon: Icon(
                  Icons.person_outline_rounded,
                  size: 19,
                  color: AppColors.textMuted,
                ),
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Please enter the business owner name';
                }
                return null;
              },
            ),

            const SizedBox(height: 15),

            // Field 2: Business Name
            _buildFieldLabel('Business Name'),
            const SizedBox(height: 6),
            TextFormField(
              controller: _businessNameController,
              textInputAction: TextInputAction.next,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                hintText: 'Enter your shop or company name',
                prefixIcon: Icon(
                  Icons.storefront_outlined,
                  size: 19,
                  color: AppColors.textMuted,
                ),
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Please enter your business name';
                }
                return null;
              },
            ),

            const SizedBox(height: 15),

            // Field 3: Business Email
            _buildFieldLabel('Business Email'),
            const SizedBox(height: 6),
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                hintText: 'name@yourbusiness.com',
                prefixIcon: Icon(
                  Icons.mail_outline_rounded,
                  size: 19,
                  color: AppColors.textMuted,
                ),
              ),
              validator: (val) {
                final trimmed = val?.trim() ?? '';
                if (trimmed.isEmpty) {
                  return 'Please enter your business email';
                }
                final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
                if (!emailRegex.hasMatch(trimmed)) {
                  return 'Please enter a valid email address';
                }
                return null;
              },
            ),

            const SizedBox(height: 15),

            // Field 4: Business Type Dropdown
            _buildFieldLabel('Business Type'),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _selectedBusinessType,
              isExpanded: true,
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: AppColors.textSecondary,
              ),
              dropdownColor: AppColors.surface,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textPrimary,
                fontFamily: 'Segoe UI',
              ),
              decoration: const InputDecoration(
                hintText: 'Select your business category',
                prefixIcon: Icon(
                  Icons.category_outlined,
                  size: 19,
                  color: AppColors.textMuted,
                ),
              ),
              items: _businessTypes
                  .map(
                    (type) => DropdownMenuItem<String>(
                      value: type,
                      child: Text(type, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                setState(() => _selectedBusinessType = value);
              },
              validator: (val) {
                if (val == null || val.isEmpty) {
                  return 'Please select a business type';
                }
                return null;
              },
            ),

            const SizedBox(height: 18),

            // 5th: Agreement Checkbox
            InkWell(
              onTap: () {
                setState(() {
                  _isAgreed = !_isAgreed;
                  if (_isAgreed) _showAgreeError = false;
                });
              },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: Checkbox(
                        value: _isAgreed,
                        activeColor: AppColors.primary,
                        side: BorderSide(
                          color: _showAgreeError
                              ? AppColors.danger
                              : AppColors.borderStrong,
                          width: 1.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        onChanged: (checked) {
                          setState(() {
                            _isAgreed = checked ?? false;
                            if (_isAgreed) _showAgreeError = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'I agree to save these business details and create my store profile.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showAgreeError)
              const Padding(
                padding: EdgeInsets.only(left: 32, top: 3),
                child: Text(
                  'Please check this box before continuing.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.danger),
                ),
              ),

            const SizedBox(height: 22),

            // Submit Button: Create Business Profile
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: _isSubmitting ? null : _submitProfile,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: AppColors.primary.withValues(
                    alpha: 0.55,
                  ),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Create Business Profile',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward_rounded, size: 17),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogoUploader() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: _pickLogo,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _logoBytes != null
                      ? AppColors.primary.withValues(alpha: 0.45)
                      : AppColors.borderStrong,
                  width: 1.2,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: _logoBytes != null
                  ? Image.memory(
                      _logoBytes!,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                    )
                  : const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 24,
                          color: AppColors.primary,
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Logo',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Business Logo',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Upload PNG, JPG or WebP from your device',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickLogo,
                      icon: const Icon(
                        Icons.upload_file_outlined,
                        size: 14,
                        color: AppColors.primaryDark,
                      ),
                      label: Text(
                        _logoBytes != null ? 'Change Logo' : 'Choose File',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.primaryLight,
                        side: const BorderSide(color: AppColors.accentSoft),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 30),
                      ),
                    ),
                    if (_logoBytes != null)
                      TextButton(
                        onPressed: _removeLogo,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.danger,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: const Size(0, 30),
                        ),
                        child: const Text(
                          'Remove',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    );
  }
}
