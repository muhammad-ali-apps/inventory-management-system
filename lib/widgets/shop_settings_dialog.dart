import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';

class _CountryPhoneSpec {
  final String iso;
  final String name;
  final String dialCode;
  final int minDigits;
  final int maxDigits;
  final String? pattern;

  const _CountryPhoneSpec(
    this.iso,
    this.name,
    this.dialCode,
    this.minDigits,
    this.maxDigits, [
    this.pattern,
  ]);
}

class ShopSettingsDialog extends StatefulWidget {
  const ShopSettingsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => const ShopSettingsDialog(),
    );
  }

  @override
  State<ShopSettingsDialog> createState() => _ShopSettingsDialogState();
}

class _ShopSettingsDialogState extends State<ShopSettingsDialog> {
  static const List<_CountryPhoneSpec> _worldCountries = [
    _CountryPhoneSpec('AF', 'Afghanistan', '+93', 9, 9, r'^7\d{8}$'),
    _CountryPhoneSpec('AL', 'Albania', '+355', 9, 9, r'^[2-6]\d{8}$'),
    _CountryPhoneSpec('DZ', 'Algeria', '+213', 9, 9, r'^[567]\d{8}$'),
    _CountryPhoneSpec('AD', 'Andorra', '+376', 6, 9),
    _CountryPhoneSpec('AO', 'Angola', '+244', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('AG', 'Antigua and Barbuda', '+1268', 7, 7),
    _CountryPhoneSpec('AR', 'Argentina', '+54', 10, 10),
    _CountryPhoneSpec('AM', 'Armenia', '+374', 8, 8),
    _CountryPhoneSpec('AU', 'Australia', '+61', 9, 9, r'^[23478]\d{8}$'),
    _CountryPhoneSpec('AT', 'Austria', '+43', 10, 11),
    _CountryPhoneSpec('AZ', 'Azerbaijan', '+994', 9, 9),
    _CountryPhoneSpec('BS', 'Bahamas', '+1242', 7, 7),
    _CountryPhoneSpec('BH', 'Bahrain', '+973', 8, 8, r'^[136]\d{7}$'),
    _CountryPhoneSpec('BD', 'Bangladesh', '+880', 10, 10, r'^1[3-9]\d{8}$'),
    _CountryPhoneSpec('BB', 'Barbados', '+1246', 7, 7),
    _CountryPhoneSpec('BY', 'Belarus', '+375', 9, 9),
    _CountryPhoneSpec('BE', 'Belgium', '+32', 9, 9, r'^[1-9]\d{8}$'),
    _CountryPhoneSpec('BZ', 'Belize', '+501', 7, 7),
    _CountryPhoneSpec('BJ', 'Benin', '+229', 8, 8),
    _CountryPhoneSpec('BT', 'Bhutan', '+975', 8, 8),
    _CountryPhoneSpec('BO', 'Bolivia', '+591', 8, 8),
    _CountryPhoneSpec('BA', 'Bosnia and Herzegovina', '+387', 8, 9),
    _CountryPhoneSpec('BW', 'Botswana', '+267', 8, 8),
    _CountryPhoneSpec('BR', 'Brazil', '+55', 10, 11, r'^[1-9]\d{9,10}$'),
    _CountryPhoneSpec('BN', 'Brunei', '+673', 7, 7),
    _CountryPhoneSpec('BG', 'Bulgaria', '+359', 9, 9),
    _CountryPhoneSpec('BF', 'Burkina Faso', '+226', 8, 8),
    _CountryPhoneSpec('BI', 'Burundi', '+257', 8, 8),
    _CountryPhoneSpec('KH', 'Cambodia', '+855', 8, 9),
    _CountryPhoneSpec('CM', 'Cameroon', '+237', 9, 9, r'^[26]\d{8}$'),
    _CountryPhoneSpec('CA', 'Canada', '+1', 10, 10, r'^[2-9]\d{2}[2-9]\d{6}$'),
    _CountryPhoneSpec('CV', 'Cape Verde', '+238', 7, 7),
    _CountryPhoneSpec('CF', 'Central African Republic', '+236', 8, 8),
    _CountryPhoneSpec('TD', 'Chad', '+235', 8, 8),
    _CountryPhoneSpec('CL', 'Chile', '+56', 9, 9),
    _CountryPhoneSpec('CN', 'China', '+86', 11, 11, r'^1[3-9]\d{9}$'),
    _CountryPhoneSpec('CO', 'Colombia', '+57', 10, 10, r'^3\d{9}$'),
    _CountryPhoneSpec('KM', 'Comoros', '+269', 7, 7),
    _CountryPhoneSpec('CG', 'Congo', '+242', 9, 9),
    _CountryPhoneSpec('CD', 'Congo (DRC)', '+243', 9, 9),
    _CountryPhoneSpec('CR', 'Costa Rica', '+506', 8, 8),
    _CountryPhoneSpec('CI', "Cote d'Ivoire", '+225', 10, 10),
    _CountryPhoneSpec('HR', 'Croatia', '+385', 9, 9),
    _CountryPhoneSpec('CU', 'Cuba', '+53', 8, 8),
    _CountryPhoneSpec('CY', 'Cyprus', '+357', 8, 8),
    _CountryPhoneSpec('CZ', 'Czech Republic', '+420', 9, 9),
    _CountryPhoneSpec('DK', 'Denmark', '+45', 8, 8),
    _CountryPhoneSpec('DJ', 'Djibouti', '+253', 8, 8),
    _CountryPhoneSpec('DM', 'Dominica', '+1767', 7, 7),
    _CountryPhoneSpec('DO', 'Dominican Republic', '+1809', 7, 7),
    _CountryPhoneSpec('EC', 'Ecuador', '+593', 9, 9),
    _CountryPhoneSpec('EG', 'Egypt', '+20', 10, 10, r'^1[0125]\d{8}$'),
    _CountryPhoneSpec('SV', 'El Salvador', '+503', 8, 8),
    _CountryPhoneSpec('GQ', 'Equatorial Guinea', '+240', 9, 9),
    _CountryPhoneSpec('ER', 'Eritrea', '+291', 7, 7),
    _CountryPhoneSpec('EE', 'Estonia', '+372', 7, 8),
    _CountryPhoneSpec('SZ', 'Eswatini', '+268', 8, 8),
    _CountryPhoneSpec('ET', 'Ethiopia', '+251', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('FJ', 'Fiji', '+679', 7, 7),
    _CountryPhoneSpec('FI', 'Finland', '+358', 9, 10),
    _CountryPhoneSpec('FR', 'France', '+33', 9, 9, r'^[1-79]\d{8}$'),
    _CountryPhoneSpec('GA', 'Gabon', '+241', 7, 8),
    _CountryPhoneSpec('GM', 'Gambia', '+220', 7, 7),
    _CountryPhoneSpec('GE', 'Georgia', '+995', 9, 9),
    _CountryPhoneSpec('DE', 'Germany', '+49', 10, 11, r'^(1[567]\d{8,9}|[2-9]\d{9,10})$'),
    _CountryPhoneSpec('GH', 'Ghana', '+233', 9, 9),
    _CountryPhoneSpec('GR', 'Greece', '+30', 10, 10, r'^[26]\d{9}$'),
    _CountryPhoneSpec('GD', 'Grenada', '+1473', 7, 7),
    _CountryPhoneSpec('GT', 'Guatemala', '+502', 8, 8),
    _CountryPhoneSpec('GN', 'Guinea', '+224', 9, 9),
    _CountryPhoneSpec('GW', 'Guinea-Bissau', '+245', 7, 9),
    _CountryPhoneSpec('GY', 'Guyana', '+592', 7, 7),
    _CountryPhoneSpec('HT', 'Haiti', '+509', 8, 8),
    _CountryPhoneSpec('HN', 'Honduras', '+504', 8, 8),
    _CountryPhoneSpec('HK', 'Hong Kong', '+852', 8, 8, r'^[235689]\d{7}$'),
    _CountryPhoneSpec('HU', 'Hungary', '+36', 9, 9),
    _CountryPhoneSpec('IS', 'Iceland', '+354', 7, 7),
    _CountryPhoneSpec(
      'IN',
      'India',
      '+91',
      10,
      10,
      r'^([6-9]\d{9}|(11|20|22|33|40|44|79|80)\d{8})$',
    ),
    _CountryPhoneSpec('ID', 'Indonesia', '+62', 9, 12, r'^8\d{8,11}$'),
    _CountryPhoneSpec('IR', 'Iran', '+98', 10, 10, r'^(9\d{9}|[1-8]\d{9})$'),
    _CountryPhoneSpec('IQ', 'Iraq', '+964', 10, 10, r'^7[3-9]\d{8}$'),
    _CountryPhoneSpec('IE', 'Ireland', '+353', 9, 9, r'^8[35679]\d{7}$'),
    _CountryPhoneSpec('IL', 'Israel', '+972', 9, 9, r'^5\d{8}$'),
    _CountryPhoneSpec('IT', 'Italy', '+39', 9, 10, r'^3\d{8,9}$'),
    _CountryPhoneSpec('JM', 'Jamaica', '+1876', 7, 7),
    _CountryPhoneSpec('JP', 'Japan', '+81', 10, 10, r'^([789]0\d{8}|[1-9]\d{9})$'),
    _CountryPhoneSpec('JO', 'Jordan', '+962', 9, 9, r'^7[789]\d{7}$'),
    _CountryPhoneSpec('KZ', 'Kazakhstan', '+7', 10, 10, r'^7\d{9}$'),
    _CountryPhoneSpec('KE', 'Kenya', '+254', 9, 9, r'^[17]\d{8}$'),
    _CountryPhoneSpec('KI', 'Kiribati', '+686', 8, 8),
    _CountryPhoneSpec('KW', 'Kuwait', '+965', 8, 8, r'^[2569]\d{7}$'),
    _CountryPhoneSpec('KG', 'Kyrgyzstan', '+996', 9, 9),
    _CountryPhoneSpec('LA', 'Laos', '+856', 9, 10),
    _CountryPhoneSpec('LV', 'Latvia', '+371', 8, 8),
    _CountryPhoneSpec('LB', 'Lebanon', '+961', 7, 8),
    _CountryPhoneSpec('LS', 'Lesotho', '+266', 8, 8),
    _CountryPhoneSpec('LR', 'Liberia', '+231', 7, 9),
    _CountryPhoneSpec('LY', 'Libya', '+218', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('LI', 'Liechtenstein', '+423', 7, 9),
    _CountryPhoneSpec('LT', 'Lithuania', '+370', 8, 8),
    _CountryPhoneSpec('LU', 'Luxembourg', '+352', 9, 9),
    _CountryPhoneSpec('MO', 'Macau', '+853', 8, 8),
    _CountryPhoneSpec('MG', 'Madagascar', '+261', 9, 9),
    _CountryPhoneSpec('MW', 'Malawi', '+265', 9, 9),
    _CountryPhoneSpec('MY', 'Malaysia', '+60', 9, 10, r'^(1\d{8,9}|[3-9]\d{8})$'),
    _CountryPhoneSpec('MV', 'Maldives', '+960', 7, 7, r'^[3679]\d{6}$'),
    _CountryPhoneSpec('ML', 'Mali', '+223', 8, 8),
    _CountryPhoneSpec('MT', 'Malta', '+356', 8, 8),
    _CountryPhoneSpec('MH', 'Marshall Islands', '+692', 7, 7),
    _CountryPhoneSpec('MR', 'Mauritania', '+222', 8, 8),
    _CountryPhoneSpec('MU', 'Mauritius', '+230', 8, 8),
    _CountryPhoneSpec('MX', 'Mexico', '+52', 10, 10, r'^[1-9]\d{9}$'),
    _CountryPhoneSpec('FM', 'Micronesia', '+691', 7, 7),
    _CountryPhoneSpec('MD', 'Moldova', '+373', 8, 8),
    _CountryPhoneSpec('MC', 'Monaco', '+377', 8, 9),
    _CountryPhoneSpec('MN', 'Mongolia', '+976', 8, 8),
    _CountryPhoneSpec('ME', 'Montenegro', '+382', 8, 8),
    _CountryPhoneSpec('MA', 'Morocco', '+212', 9, 9, r'^[567]\d{8}$'),
    _CountryPhoneSpec('MZ', 'Mozambique', '+258', 9, 9),
    _CountryPhoneSpec('MM', 'Myanmar', '+95', 8, 10),
    _CountryPhoneSpec('NA', 'Namibia', '+264', 9, 9),
    _CountryPhoneSpec('NR', 'Nauru', '+674', 7, 7),
    _CountryPhoneSpec('NP', 'Nepal', '+977', 10, 10, r'^9[678]\d{8}$'),
    _CountryPhoneSpec('NL', 'Netherlands', '+31', 9, 9, r'^[1-9]\d{8}$'),
    _CountryPhoneSpec('NZ', 'New Zealand', '+64', 8, 10, r'^[2-9]\d{7,9}$'),
    _CountryPhoneSpec('NI', 'Nicaragua', '+505', 8, 8),
    _CountryPhoneSpec('NE', 'Niger', '+227', 8, 8),
    _CountryPhoneSpec('NG', 'Nigeria', '+234', 10, 10, r'^[789][01]\d{8}$'),
    _CountryPhoneSpec('KP', 'North Korea', '+850', 9, 10),
    _CountryPhoneSpec('MK', 'North Macedonia', '+389', 8, 8),
    _CountryPhoneSpec('NO', 'Norway', '+47', 8, 8, r'^[2-9]\d{7}$'),
    _CountryPhoneSpec('OM', 'Oman', '+968', 8, 8, r'^(9\d{7}|7[12789]\d{6}|2[2-6]\d{6})$'),
    _CountryPhoneSpec(
      'PK',
      'Pakistan',
      '+92',
      9,
      10,
      r'^(3[0-7]\d{8}|(21|22|41|42|48|51|52|55|61|62|71|81|91)\d{7,8})$',
    ),
    _CountryPhoneSpec('PW', 'Palau', '+680', 7, 7),
    _CountryPhoneSpec('PS', 'Palestine', '+970', 9, 9, r'^5[69]\d{7}$'),
    _CountryPhoneSpec('PA', 'Panama', '+507', 8, 8),
    _CountryPhoneSpec('PG', 'Papua New Guinea', '+675', 8, 8),
    _CountryPhoneSpec('PY', 'Paraguay', '+595', 9, 9),
    _CountryPhoneSpec('PE', 'Peru', '+51', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('PH', 'Philippines', '+63', 10, 10, r'^9\d{9}$'),
    _CountryPhoneSpec('PL', 'Poland', '+48', 9, 9, r'^[1-9]\d{8}$'),
    _CountryPhoneSpec('PT', 'Portugal', '+351', 9, 9, r'^[29]\d{8}$'),
    _CountryPhoneSpec('QA', 'Qatar', '+974', 8, 8, r'^[34567]\d{7}$'),
    _CountryPhoneSpec('RO', 'Romania', '+40', 9, 9, r'^[237]\d{8}$'),
    _CountryPhoneSpec('RU', 'Russia', '+7', 10, 10, r'^[3489]\d{9}$'),
    _CountryPhoneSpec('RW', 'Rwanda', '+250', 9, 9, r'^7\d{8}$'),
    _CountryPhoneSpec('KN', 'Saint Kitts and Nevis', '+1869', 7, 7),
    _CountryPhoneSpec('LC', 'Saint Lucia', '+1758', 7, 7),
    _CountryPhoneSpec('VC', 'Saint Vincent', '+1784', 7, 7),
    _CountryPhoneSpec('WS', 'Samoa', '+685', 7, 7),
    _CountryPhoneSpec('SM', 'San Marino', '+378', 8, 10),
    _CountryPhoneSpec('ST', 'Sao Tome and Principe', '+239', 7, 7),
    _CountryPhoneSpec('SA', 'Saudi Arabia', '+966', 9, 9, r'^(5[013456789]\d{7}|1[1-7]\d{7})$'),
    _CountryPhoneSpec('SN', 'Senegal', '+221', 9, 9),
    _CountryPhoneSpec('RS', 'Serbia', '+381', 8, 9),
    _CountryPhoneSpec('SC', 'Seychelles', '+248', 7, 7),
    _CountryPhoneSpec('SL', 'Sierra Leone', '+232', 8, 8),
    _CountryPhoneSpec('SG', 'Singapore', '+65', 8, 8, r'^[689]\d{7}$'),
    _CountryPhoneSpec('SK', 'Slovakia', '+421', 9, 9),
    _CountryPhoneSpec('SI', 'Slovenia', '+386', 8, 8),
    _CountryPhoneSpec('SB', 'Solomon Islands', '+677', 7, 7),
    _CountryPhoneSpec('SO', 'Somalia', '+252', 8, 9),
    _CountryPhoneSpec('ZA', 'South Africa', '+27', 9, 9, r'^[1-8]\d{8}$'),
    _CountryPhoneSpec('KR', 'South Korea', '+82', 9, 10, r'^(1[016789]\d{7,8}|[2-6]\d{7,8})$'),
    _CountryPhoneSpec('SS', 'South Sudan', '+211', 9, 9),
    _CountryPhoneSpec('ES', 'Spain', '+34', 9, 9, r'^[6789]\d{8}$'),
    _CountryPhoneSpec('LK', 'Sri Lanka', '+94', 9, 9, r'^7[0-8]\d{7}$'),
    _CountryPhoneSpec('SD', 'Sudan', '+249', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('SR', 'Suriname', '+597', 7, 7),
    _CountryPhoneSpec('SE', 'Sweden', '+46', 9, 9, r'^7\d{8}$'),
    _CountryPhoneSpec('CH', 'Switzerland', '+41', 9, 9, r'^[1-9]\d{8}$'),
    _CountryPhoneSpec('SY', 'Syria', '+963', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('TW', 'Taiwan', '+886', 9, 9, r'^9\d{8}$'),
    _CountryPhoneSpec('TJ', 'Tajikistan', '+992', 9, 9),
    _CountryPhoneSpec('TZ', 'Tanzania', '+255', 9, 9, r'^[67]\d{8}$'),
    _CountryPhoneSpec('TH', 'Thailand', '+66', 9, 9, r'^[2689]\d{8}$'),
    _CountryPhoneSpec('TL', 'Timor-Leste', '+670', 8, 8),
    _CountryPhoneSpec('TG', 'Togo', '+228', 8, 8),
    _CountryPhoneSpec('TO', 'Tonga', '+676', 7, 7),
    _CountryPhoneSpec('TT', 'Trinidad and Tobago', '+1868', 7, 7),
    _CountryPhoneSpec('TN', 'Tunisia', '+216', 8, 8),
    _CountryPhoneSpec('TR', 'Turkey', '+90', 10, 10, r'^[2345]\d{9}$'),
    _CountryPhoneSpec('TM', 'Turkmenistan', '+993', 8, 8),
    _CountryPhoneSpec('TV', 'Tuvalu', '+688', 6, 6),
    _CountryPhoneSpec('UG', 'Uganda', '+256', 9, 9, r'^7\d{8}$'),
    _CountryPhoneSpec('UA', 'Ukraine', '+380', 9, 9),
    _CountryPhoneSpec(
      'AE',
      'United Arab Emirates',
      '+971',
      8,
      9,
      r'^(5[024568]\d{7}|[234679]\d{7})$',
    ),
    _CountryPhoneSpec(
      'GB',
      'United Kingdom',
      '+44',
      10,
      10,
      r'^(7[1-9]\d{8}|[123]\d{9})$',
    ),
    _CountryPhoneSpec(
      'US',
      'United States',
      '+1',
      10,
      10,
      r'^[2-9]\d{2}[2-9]\d{6}$',
    ),
    _CountryPhoneSpec('UY', 'Uruguay', '+598', 8, 8),
    _CountryPhoneSpec('UZ', 'Uzbekistan', '+998', 9, 9),
    _CountryPhoneSpec('VU', 'Vanuatu', '+678', 7, 7),
    _CountryPhoneSpec('VA', 'Vatican City', '+379', 8, 10),
    _CountryPhoneSpec('VE', 'Venezuela', '+58', 10, 10),
    _CountryPhoneSpec('VN', 'Vietnam', '+84', 9, 10, r'^[35789]\d{8,9}$'),
    _CountryPhoneSpec('YE', 'Yemen', '+967', 9, 9, r'^7\d{8}$'),
    _CountryPhoneSpec('ZM', 'Zambia', '+260', 9, 9),
    _CountryPhoneSpec('ZW', 'Zimbabwe', '+263', 9, 9),
  ];

  static const Set<String> _defaultTaglines = {
    'POS & Inventory Management System',
    'Inventory & POS Management System',
  };

  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _taglineController;
  late TextEditingController _addressController;
  late TextEditingController _phoneController;

  late String _selectedIso;
  Uint8List? _pendingLogoBytes;
  bool _pendingClearLogo = false;
  bool _isSaving = false;

  _CountryPhoneSpec get _selectedCountry => _worldCountries.firstWhere(
    (c) => c.iso == _selectedIso,
    orElse: () => _worldCountries.firstWhere((c) => c.iso == 'PK'),
  );

  @override
  void initState() {
    super.initState();
    final profile = ShopProfileService();

    // Leave built-in default placeholder values blank so only hint text shows
    final initialName = profile.shopName.trim() == AppStrings.appName
        ? ''
        : profile.shopName.trim();
    final initialTagline = _defaultTaglines.contains(profile.shopTagline.trim())
        ? ''
        : profile.shopTagline.trim();
    final initialAddress = profile.shopAddress.trim() == AppStrings.shopAddress
        ? ''
        : profile.shopAddress.trim();

    final isDefaultPhone = profile.shopPhone.trim() == AppStrings.shopPhone;
    final parsedPhone = isDefaultPhone
        ? (iso: 'PK', digits: '')
        : _parseExistingPhone(profile.shopPhone);

    _selectedIso = parsedPhone.iso;
    _nameController = TextEditingController(text: initialName);
    _taglineController = TextEditingController(text: initialTagline);
    _addressController = TextEditingController(text: initialAddress);
    _phoneController = TextEditingController(text: parsedPhone.digits);
    _pendingLogoBytes = profile.logoBytes;
  }

  ({String iso, String digits}) _parseExistingPhone(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (iso: 'PK', digits: '');

    final sorted = List<_CountryPhoneSpec>.from(_worldCountries)
      ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));

    for (final c in sorted) {
      if (trimmed.startsWith(c.dialCode)) {
        final restDigits = trimmed
            .substring(c.dialCode.length)
            .replaceAll(RegExp(r'\D'), '');
        return (iso: c.iso, digits: restDigits);
      }
    }

    return (iso: 'PK', digits: trimmed.replaceAll(RegExp(r'\D'), ''));
  }

  bool _isDummySequence(String digits) {
    if (digits.length < 6) return false;
    // Reject all identical digits (e.g., 0000000000, 1111111111, 3333333333)
    if (RegExp(r'^(\d)\1+$').hasMatch(digits)) return true;
    // Reject strictly ascending or descending sequences (e.g., 1234567890, 9876543210)
    const asc = '01234567890123456789';
    const desc = '98765432109876543210';
    if (asc.contains(digits) || desc.contains(digits)) return true;
    return false;
  }

  String? _validatePhoneNumber(String? rawValue, _CountryPhoneSpec country) {
    final digits = (rawValue ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return 'Enter a valid ${country.name} (${country.dialCode}) number.';
    }
    if (digits.startsWith('0')) {
      return 'Do not include leading 0 after ${country.dialCode}.';
    }
    if (digits.length < country.minDigits ||
        digits.length > country.maxDigits) {
      return 'Enter a valid ${country.name} (${country.dialCode}) number.';
    }
    if (_isDummySequence(digits)) {
      return 'Enter a real ${country.name} (${country.dialCode}) number.';
    }
    if (country.pattern != null &&
        !RegExp(country.pattern!).hasMatch(digits)) {
      return 'Not a valid ${country.name} (${country.dialCode}) number format.';
    }
    return null;
  }

  bool get _isPhoneComplete =>
      _validatePhoneNumber(_phoneController.text, _selectedCountry) == null;

  @override
  void dispose() {
    _nameController.dispose();
    _taglineController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      );

      if (file != null) {
        final bytes = await file.xFile.readAsBytes();
        if (bytes.isNotEmpty && mounted) {
          setState(() {
            _pendingLogoBytes = bytes;
            _pendingClearLogo = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error picking image: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  void _removeLogo() {
    setState(() {
      _pendingLogoBytes = null;
      _pendingClearLogo = true;
    });
  }

  Future<void> _saveSettings() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    if (!_isPhoneComplete) return;

    setState(() => _isSaving = true);
    try {
      String? logoBase64;
      if (_pendingLogoBytes != null) {
        logoBase64 = base64Encode(_pendingLogoBytes!);
      }

      final digits = _phoneController.text.replaceAll(RegExp(r'\D'), '');
      final fullPhone = '${_selectedCountry.dialCode} $digits';

      await ShopProfileService().updateProfile(
        name: _nameController.text,
        tagline: _taglineController.text,
        address: _addressController.text,
        phone: fullPhone,
        logoBase64Data: logoBase64,
        clearLogo: _pendingClearLogo,
      );

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Widget _buildLabel(String text, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.secondary,
            ),
          ),
          if (required)
            const Text(
              ' *',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.danger,
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({String? hintText}) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
      isDense: true,
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
      ),
      errorStyle: const TextStyle(fontSize: 11.5),
    );
  }

  String _computeInitials() {
    final typed = _nameController.text.trim();
    final source = typed.isNotEmpty ? typed : ShopProfileService().shopName;
    if (source.trim().isEmpty) return 'SM';
    final parts = source.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return ((parts[0].isNotEmpty ? parts[0][0] : '') +
              (parts[1].isNotEmpty ? parts[1][0] : ''))
          .toUpperCase();
    }
    return source.length >= 2
        ? source.substring(0, 2).toUpperCase()
        : source.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final currentInitials = _computeInitials();
    final country = _selectedCountry;
    final canSave =
        !_isSaving && _nameController.text.trim().isNotEmpty && _isPhoneComplete;

    return Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 650),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Minimal Close Button Row
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                child: IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 19,
                    color: AppColors.textSecondary,
                  ),
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(),
                ),
              ),
            ),

            // Form Content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Centered Avatar / Logo + Upload Action Directly Below
                      Center(
                        child: Column(
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.cardBorder,
                                  width: 1.2,
                                ),
                                color: AppColors.surface,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child:
                                  _pendingLogoBytes != null &&
                                      _pendingLogoBytes!.isNotEmpty
                                  ? Image.memory(
                                      _pendingLogoBytes!,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(
                                      color: AppColors.secondary,
                                      child: Center(
                                        child: Text(
                                          currentInitials,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 24,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _isSaving ? null : _pickLogo,
                                  icon: const Icon(
                                    Icons.upload_outlined,
                                    size: 15,
                                  ),
                                  label: Text(
                                    _pendingLogoBytes != null
                                        ? 'Change Image'
                                        : 'Upload Image',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.primary,
                                    side: BorderSide(
                                      color: AppColors.primary.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    minimumSize: const Size(0, 32),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusSm,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_pendingLogoBytes != null)
                                  TextButton(
                                    onPressed: _isSaving ? null : _removeLogo,
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.danger,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    child: const Text(
                                      'Remove',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Business Name
                      _buildLabel('Business Name', required: true),
                      TextFormField(
                        controller: _nameController,
                        enabled: !_isSaving,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                        decoration: _inputDecoration(
                          hintText: 'Enter business name',
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Business name is required.';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 12),

                      // Subtitle
                      _buildLabel('Subtitle'),
                      TextFormField(
                        controller: _taglineController,
                        enabled: !_isSaving,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                        decoration: _inputDecoration(
                          hintText: 'Enter business subtitle',
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Business Location
                      _buildLabel('Business Location'),
                      TextFormField(
                        controller: _addressController,
                        enabled: !_isSaving,
                        minLines: 1,
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                        decoration: _inputDecoration(
                          hintText: 'Enter business location',
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Business Number with Worldwide Country Code Selector
                      _buildLabel('Business Number', required: true),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 118,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('iso-$_selectedIso'),
                              initialValue: _selectedIso,
                              isExpanded: true,
                              menuMaxHeight: 320,
                              decoration: _inputDecoration(),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                              selectedItemBuilder: (context) => _worldCountries
                                  .map(
                                    (c) => Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        '${c.iso} ${c.dialCode}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              items: _worldCountries
                                  .map(
                                    (c) => DropdownMenuItem<String>(
                                      value: c.iso,
                                      child: Text(
                                        '${c.name} (${c.dialCode})',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _isSaving
                                  ? null
                                  : (val) {
                                      if (val != null) {
                                        setState(() {
                                          _selectedIso = val;
                                          final nextMax =
                                              _selectedCountry.maxDigits;
                                          final currentDigits = _phoneController
                                              .text
                                              .replaceAll(RegExp(r'\D'), '');
                                          if (currentDigits.length > nextMax) {
                                            _phoneController.text =
                                                currentDigits.substring(
                                                  0,
                                                  nextMax,
                                                );
                                          }
                                        });
                                        if (_phoneController.text.isNotEmpty) {
                                          _formKey.currentState?.validate();
                                        }
                                      }
                                    },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _phoneController,
                              enabled: !_isSaving,
                              keyboardType: TextInputType.phone,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              onChanged: (_) => setState(() {}),
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(
                                  country.maxDigits,
                                ),
                              ],
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textPrimary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                              decoration: _inputDecoration(
                                hintText: 'Enter business number',
                              ),
                              validator: (value) =>
                                  _validatePhoneNumber(value, country),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const Divider(color: AppColors.cardBorder, height: 1),

            // Footer Actions
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
                      side: const BorderSide(color: AppColors.cardBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      minimumSize: const Size(0, 36),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: canSave ? _saveSettings : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.primary.withValues(
                        alpha: 0.45,
                      ),
                      disabledForegroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 9,
                      ),
                      minimumSize: const Size(0, 36),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                    ),
                    child: Text(
                      _isSaving ? 'Saving...' : 'Save',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
