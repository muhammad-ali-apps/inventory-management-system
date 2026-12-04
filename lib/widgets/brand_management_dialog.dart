import 'dart:async';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../utils/constants.dart';

/// Dialog for managing saved product brands with rename (atomic product update)
/// and safe deletion that warns and protects products assigned to a brand.
class BrandManagementDialog extends StatefulWidget {
  final VoidCallback onChanged;

  const BrandManagementDialog({super.key, required this.onChanged});

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onChanged,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => BrandManagementDialog(onChanged: onChanged),
    );
  }

  @override
  State<BrandManagementDialog> createState() => _BrandManagementDialogState();
}

class _BrandManagementDialogState extends State<BrandManagementDialog> {
  final CompatibilityRepository _compatRepo = CompatibilityRepository();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _nameFocusNode = FocusNode();

  List<String> _brands = [];
  Map<String, int> _productCounts = {};
  String _searchQuery = '';
  bool _isLoading = true;
  bool _isSaving = false;

  String? _statusMessage;
  bool _statusIsError = false;
  Timer? _notificationTimer;

  @override
  void initState() {
    super.initState();
    _loadBrands(showLoader: true);
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    _nameController.dispose();
    _searchController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  int _countForBrand(String brand) {
    return _productCounts[brand.trim().toLowerCase()] ?? 0;
  }

  List<String> get _filteredBrands {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _brands;
    return _brands.where((b) => b.toLowerCase().contains(q)).toList();
  }

  void _showNotification(String message, {bool isError = false}) {
    _notificationTimer?.cancel();
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
    _notificationTimer = Timer(
      Duration(milliseconds: isError ? 4000 : 2800),
      () {
        if (mounted) {
          setState(() => _statusMessage = null);
        }
      },
    );
  }

  Future<void> _loadBrands({bool showLoader = false}) async {
    if (showLoader) {
      setState(() => _isLoading = true);
    }
    try {
      final results = await Future.wait<dynamic>([
        _compatRepo.getManagedBrands(),
        _compatRepo.getBrandProductCounts(),
      ]);
      if (!mounted) return;
      setState(() {
        _brands = results[0] as List<String>;
        _productCounts = results[1] as Map<String, int>;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showNotification('Failed to load brands: $e', isError: true);
    }
  }

  Future<void> _addBrand() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showNotification('Please enter a brand name.', isError: true);
      _nameFocusNode.requestFocus();
      return;
    }

    setState(() => _isSaving = true);
    try {
      final res = await _compatRepo.addProductBrand(name);
      if (!mounted) return;
      if (res == -1) {
        setState(() => _isSaving = false);
        _showNotification('Brand "$name" already exists.', isError: true);
        _nameFocusNode.requestFocus();
        return;
      }
      _nameController.clear();
      await _loadBrands(showLoader: false);
      widget.onChanged();
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification('Added brand "$name".');
      _nameFocusNode.requestFocus();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification('Error adding brand: $e', isError: true);
    }
  }

  Future<void> _openRenameDialog(String brand) async {
    if (_isSaving) return;
    final ctrl = TextEditingController(text: brand);
    String? errorText;
    final affectedCount = _countForBrand(brand);

    final renamedTo = await showDialog<String>(
      context: context,
      builder: (dialogCtx) {
        bool submitting = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> save() async {
              if (submitting) return;
              final newName = ctrl.text.trim();
              if (newName.isEmpty) {
                setDialogState(() => errorText = 'Brand name cannot be empty.');
                return;
              }
              setDialogState(() {
                submitting = true;
                errorText = null;
              });
              try {
                final res = await _compatRepo.renameProductBrand(
                  oldName: brand,
                  newName: newName,
                );
                if (!dialogCtx.mounted) return;
                if (res == -1) {
                  setDialogState(() {
                    submitting = false;
                    errorText = 'A brand named "$newName" already exists.';
                  });
                  return;
                }
                Navigator.of(dialogCtx).pop(newName);
              } catch (e) {
                if (!dialogCtx.mounted) return;
                setDialogState(() {
                  submitting = false;
                  errorText = 'Failed to rename brand: $e';
                });
              }
            }

            return AlertDialog(
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              title: const Text(
                'Rename Brand',
                style: AppTheme.cardTitleStyle,
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      onSubmitted: (_) => save(),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Brand Name',
                        hintText: 'Enter brand name',
                        errorText: errorText,
                        isDense: true,
                      ),
                    ),
                    if (affectedCount > 0) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: AppTheme.subtlePanelDecoration(),
                        child: Text(
                          '$affectedCount assigned product${affectedCount == 1 ? '' : 's'} will automatically update to the new brand name.',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: submitting ? null : save,
                  child: Text(submitting ? 'Saving...' : 'Save Changes'),
                ),
              ],
            );
          },
        );
      },
    );

    ctrl.dispose();
    if (renamedTo != null && mounted) {
      await _loadBrands(showLoader: false);
      widget.onChanged();
      if (mounted) {
        _showNotification('Renamed brand to "$renamedTo".');
      }
    }
  }

  Future<void> _confirmAndDeleteBrand(String brand) async {
    if (_isSaving) return;
    final affectedCount = await _compatRepo.countProductsInBrand(brand);
    if (!mounted) return;

    final otherBrands = _brands
        .where((b) => b.toLowerCase() != brand.toLowerCase())
        .toList();

    String? reassignTarget = otherBrands.isNotEmpty ? otherBrands.first : null;
    bool clearBrand = otherBrands.isEmpty;

    final confirmed = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              title: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.danger,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Delete "$brand"?',
                      style: AppTheme.cardTitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (affectedCount == 0)
                      const Text(
                        'No products are currently assigned to this brand. Deleting it will remove it from your brand list.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      )
                    else ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.warningLight,
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          '$affectedCount product${affectedCount == 1 ? '' : 's'} currently assigned to "$brand". Products will not be deleted.',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Choose how to handle assigned products:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      RadioGroup<bool>(
                        groupValue: clearBrand,
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() => clearBrand = v);
                          }
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (otherBrands.isNotEmpty) ...[
                              const RadioListTile<bool>(
                                value: false,
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                activeColor: AppColors.primary,
                                title: Text(
                                  'Reassign to another brand',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (!clearBrand)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 28,
                                    bottom: 8,
                                  ),
                                  child: DropdownButtonFormField<String>(
                                    initialValue: reassignTarget,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Target Brand',
                                      isDense: true,
                                    ),
                                    items: otherBrands
                                        .map(
                                          (b) => DropdownMenuItem<String>(
                                            value: b,
                                            child: Text(
                                              b,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) => setDialogState(
                                      () => reassignTarget = v,
                                    ),
                                  ),
                                ),
                            ],
                            const RadioListTile<bool>(
                              value: true,
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              activeColor: AppColors.primary,
                              title: Text(
                                'Remove brand from these products',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  onPressed: () => Navigator.of(dialogCtx).pop({
                    'reassignTo': (affectedCount > 0 && !clearBrand)
                        ? reassignTarget
                        : null,
                  }),
                  child: const Text('Delete Brand'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == null || !mounted) return;
    setState(() => _isSaving = true);
    try {
      await _compatRepo.deleteProductBrandSafely(
        brandName: brand,
        reassignToBrand: confirmed['reassignTo'] as String?,
      );
      await _loadBrands(showLoader: false);
      widget.onChanged();
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification('Deleted brand "$brand".');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification('Error deleting brand: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _filteredBrands;

    return Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Dark Navy Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: const BoxDecoration(
                color: AppColors.secondary,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radiusLg),
                  topRight: Radius.circular(AppTheme.radiusLg),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.local_offer_outlined,
                      size: 17,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Text(
                      'Manage Brands',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Add Brand Row
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameController,
                      focusNode: _nameFocusNode,
                      onSubmitted: (_) => _addBrand(),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'New brand name',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _addBrand,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add Brand'),
                  ),
                ],
              ),
            ),

            // Status Banner
            if (_statusMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _statusIsError
                        ? AppColors.dangerLight
                        : AppColors.successLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: _statusIsError
                          ? AppColors.danger.withValues(alpha: 0.3)
                          : AppColors.success.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _statusIsError
                          ? AppColors.danger
                          : AppColors.success,
                    ),
                  ),
                ),
              ),

            // Search Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Search brands...',
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 17,
                    color: AppColors.textMuted,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 15),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
              ),
            ),

            const Divider(height: 1, color: AppColors.cardBorder),

            // Brand List
            Flexible(
              child: _isLoading
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  : visible.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(
                          'No matching brands found.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: visible.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 1,
                        color: AppColors.surfaceSubtle,
                      ),
                      itemBuilder: (ctx, idx) {
                        final brand = visible[idx];
                        final count = _countForBrand(brand);
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  brand,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: count > 0
                                      ? AppColors.primaryLight
                                      : AppColors.background,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$count product${count == 1 ? '' : 's'}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: count > 0
                                        ? AppColors.primary
                                        : AppColors.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Rename',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                onPressed: () => _openRenameDialog(brand),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: AppColors.danger,
                                ),
                                onPressed: () => _confirmAndDeleteBrand(brand),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),

            const Divider(height: 1, color: AppColors.cardBorder),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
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
