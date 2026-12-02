import 'dart:async';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../models/compatibility_models.dart';
import '../utils/constants.dart';

/// Dialog for managing Mobile & Laptop Accessory categories stored in SQLite
/// (`accessory_categories` table) with safe rename and delete-with-reassignment.
class CategoryManagementDialog extends StatefulWidget {
  final VoidCallback onChanged;

  const CategoryManagementDialog({super.key, required this.onChanged});

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onChanged,
  }) {
    return showDialog(
      context: context,
      builder: (_) => CategoryManagementDialog(onChanged: onChanged),
    );
  }

  @override
  State<CategoryManagementDialog> createState() =>
      _CategoryManagementDialogState();
}

class _CategoryManagementDialogState extends State<CategoryManagementDialog> {
  final CompatibilityRepository _compatRepo = CompatibilityRepository();
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocusNode = FocusNode();

  List<AccessoryCategory> _categories = [];
  Map<String, int> _productCounts = {};
  String _selectedGroup = 'mobile';
  bool _isLoading = true;
  bool _isSaving = false;

  String? _statusMessage;
  bool _statusIsError = false;
  Timer? _notificationTimer;

  @override
  void initState() {
    super.initState();
    _loadCategories(showLoader: true);
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    _nameController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  String _groupDisplayName(String groupType) {
    switch (groupType) {
      case 'mobile':
        return 'Mobile Accessories';
      case 'laptop':
        return 'Laptop Accessories';
      default:
        return 'General Accessories';
    }
  }

  int _countForCategory(AccessoryCategory cat) {
    return _productCounts[cat.name.trim().toLowerCase()] ?? 0;
  }

  void _showNotification(String message, {bool isError = false}) {
    _notificationTimer?.cancel();
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
    _notificationTimer = Timer(
      Duration(milliseconds: isError ? 4500 : 3000),
      () {
        if (mounted) {
          setState(() => _statusMessage = null);
        }
      },
    );
  }

  void _dismissNotification() {
    _notificationTimer?.cancel();
    if (_statusMessage != null) {
      setState(() => _statusMessage = null);
    }
  }

  Future<void> _loadCategories({bool showLoader = false}) async {
    if (showLoader) {
      setState(() => _isLoading = true);
    }
    try {
      final results = await Future.wait<dynamic>([
        _compatRepo.getCategories(),
        _compatRepo.getCategoryProductCounts(),
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<AccessoryCategory>;
        _productCounts = results[1] as Map<String, int>;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading categories: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showNotification('Failed to load categories: $e', isError: true);
    }
  }

  Future<void> _addCategory() async {
    if (_isSaving) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showNotification('Please enter a category name.', isError: true);
      _nameFocusNode.requestFocus();
      return;
    }

    setState(() => _isSaving = true);
    _dismissNotification();

    try {
      final result = await _compatRepo.addCategory(name, _selectedGroup);
      if (!mounted) return;

      if (result == -1) {
        setState(() => _isSaving = false);
        _showNotification('Category "$name" already exists.', isError: true);
        _nameFocusNode.requestFocus();
        return;
      }

      if (result <= 0) {
        setState(() => _isSaving = false);
        _showNotification('Could not add category "$name".', isError: true);
        return;
      }

      _nameController.clear();
      await _loadCategories(showLoader: false);
      widget.onChanged();

      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification(
        'Added "$name" to ${_groupDisplayName(_selectedGroup)}.',
      );
      _nameFocusNode.requestFocus();
    } catch (e) {
      debugPrint('Error adding category: $e');
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification('Error adding category: $e', isError: true);
    }
  }

  Future<void> _openEditCategoryDialog(AccessoryCategory category) async {
    if (category.id == null || _isSaving) return;

    final editNameCtrl = TextEditingController(text: category.name);
    String editGroup =
        (category.groupType == 'mobile' ||
            category.groupType == 'laptop' ||
            category.groupType == 'other')
        ? category.groupType
        : 'other';
    String? errorText;
    final affectedCount = _countForCategory(category);

    final updated = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        bool submitting = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> save() async {
              if (submitting) return;
              final newName = editNameCtrl.text.trim();
              if (newName.isEmpty) {
                setDialogState(
                  () => errorText = 'Category name cannot be empty.',
                );
                return;
              }
              setDialogState(() {
                submitting = true;
                errorText = null;
              });

              try {
                final res = await _compatRepo.updateCategory(
                  id: category.id!,
                  oldName: category.name,
                  newName: newName,
                  newGroupType: editGroup,
                );
                if (!dialogCtx.mounted) return;
                if (res == -1) {
                  setDialogState(() {
                    submitting = false;
                    errorText = 'A category named "$newName" already exists.';
                  });
                  return;
                }
                Navigator.of(dialogCtx).pop(true);
              } catch (e) {
                if (!dialogCtx.mounted) return;
                setDialogState(() {
                  submitting = false;
                  errorText = 'Failed to update category: $e';
                });
              }
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              title: const Text(
                'Edit Category',
                style: AppTheme.cardTitleStyle,
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: editNameCtrl,
                      autofocus: true,
                      onSubmitted: (_) => save(),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Category Name',
                        hintText: 'Enter category name',
                        errorText: errorText,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: editGroup,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Category Group',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'mobile',
                          child: Text(
                            'Mobile Accessories',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'laptop',
                          child: Text(
                            'Laptop Accessories',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'other',
                          child: Text(
                            'General Accessories',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => editGroup = v);
                      },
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
                          '$affectedCount assigned product${affectedCount == 1 ? '' : 's'} will automatically be updated to the new category name.',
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
                      : () => Navigator.of(dialogCtx).pop(false),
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

    final newNameSnapshot = editNameCtrl.text.trim();
    editNameCtrl.dispose();

    if (updated == true && mounted) {
      await _loadCategories(showLoader: false);
      widget.onChanged();
      if (mounted) {
        _showNotification('Updated category to "$newNameSnapshot".');
      }
    }
  }

  Future<void> _confirmAndDeleteCategory(AccessoryCategory category) async {
    if (category.id == null || _isSaving) return;

    // Fetch fresh count from SQLite right before deletion for accuracy
    final int affectedCount = await _compatRepo.countProductsInCategory(
      category.name,
    );
    if (!mounted) return;

    final otherCategories = _categories
        .where((c) => c.id != category.id)
        .toList();

    // Reassignment choice when products exist:
    // null means "Mark as Uncategorized", non-null string means target category name
    String? reassignTarget =
        otherCategories.isNotEmpty ? otherCategories.first.name : null;
    bool markUncategorized = otherCategories.isEmpty;

    final result = await showDialog<Map<String, dynamic>?>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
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
                      'Delete "${category.name}"?',
                      style: AppTheme.cardTitleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (affectedCount == 0)
                      const Text(
                        'No products are currently assigned to this category. Deleting it will remove it from your category list.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      )
                    else ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.warningLight,
                          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          '$affectedCount product${affectedCount == 1 ? '' : 's'} currently assigned to "${category.name}". Products and stock quantities will NOT be deleted.',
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
                        'Choose what to do with affected products:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (otherCategories.isNotEmpty) ...[
                        RadioListTile<bool>(
                          value: false,
                          groupValue: markUncategorized,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: AppColors.primary,
                          title: const Text(
                            'Reassign to another category',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onChanged: (v) {
                            if (v != null) {
                              setDialogState(() => markUncategorized = v);
                            }
                          },
                        ),
                        if (!markUncategorized)
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 28,
                              bottom: 8,
                            ),
                            child: DropdownButtonFormField<String>(
                              initialValue: reassignTarget,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Target Category',
                                isDense: true,
                              ),
                              items: otherCategories
                                  .map(
                                    (c) => DropdownMenuItem<String>(
                                      value: c.name,
                                      child: Text(
                                        '${c.name} (${c.groupLabel})',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                setDialogState(() => reassignTarget = v);
                              },
                            ),
                          ),
                      ],
                      RadioListTile<bool>(
                        value: true,
                        groupValue: markUncategorized,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        activeColor: AppColors.primary,
                        title: const Text(
                          'Mark affected products as Uncategorized',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Keeps all products and stock safe; you can assign a category later.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        onChanged: (v) {
                          if (v != null) {
                            setDialogState(() => markUncategorized = v);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(null),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: (affectedCount > 0 &&
                          !markUncategorized &&
                          (reassignTarget == null || reassignTarget!.isEmpty))
                      ? null
                      : () => Navigator.of(dialogCtx).pop({
                            'confirmed': true,
                            'reassignTo': markUncategorized
                                ? null
                                : reassignTarget,
                          }),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: Text(
                    affectedCount == 0
                        ? 'Delete Category'
                        : (markUncategorized
                            ? 'Uncategorize & Delete'
                            : 'Reassign & Delete'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (result == null || result['confirmed'] != true || !mounted) return;

    final String? targetCat = result['reassignTo'] as String?;
    setState(() => _isSaving = true);
    try {
      await _compatRepo.deleteCategorySafely(
        id: category.id!,
        categoryName: category.name,
        reassignToCategory: targetCat,
      );
      await _loadCategories(showLoader: false);
      widget.onChanged();
      if (!mounted) return;
      setState(() => _isSaving = false);

      if (affectedCount > 0 && targetCat != null) {
        _showNotification(
          'Deleted "${category.name}" and reassigned $affectedCount product${affectedCount == 1 ? '' : 's'} to "$targetCat".',
        );
      } else if (affectedCount > 0) {
        _showNotification(
          'Deleted "${category.name}". $affectedCount product${affectedCount == 1 ? '' : 's'} marked Uncategorized.',
        );
      } else {
        _showNotification('Deleted "${category.name}".');
      }
    } catch (e) {
      debugPrint('Error deleting category: $e');
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showNotification('Error deleting category: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mobileCats = _categories
        .where((c) => c.groupType == 'mobile')
        .toList();
    final laptopCats = _categories
        .where((c) => c.groupType == 'laptop')
        .toList();
    final otherCats = _categories
        .where((c) => c.groupType != 'mobile' && c.groupType != 'laptop')
        .toList();

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      backgroundColor: AppColors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660, maxHeight: 640),
        child: Column(
          children: [
            // 1. Dark Navy Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: const BoxDecoration(
                color: AppColors.secondary,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radiusLg),
                  topRight: Radius.circular(AppTheme.radiusLg),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.category_outlined,
                    color: AppColors.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Manage Accessory Categories',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Organize Mobile Accessories and Laptop Accessories categories.',
                          style: TextStyle(
                            color: AppColors.sidebarTextMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // 2. Add New Category Form + Temporary Notification Banner
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: SizedBox(
                          height: 40,
                          child: TextField(
                            controller: _nameController,
                            focusNode: _nameFocusNode,
                            onSubmitted: (_) => _addCategory(),
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Enter category name',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 0,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: SizedBox(
                          height: 40,
                          child: DropdownButtonFormField<String>(
                            initialValue: _selectedGroup,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 0,
                              ),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'mobile',
                                child: Text(
                                  'Mobile Accessories',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'laptop',
                                child: Text(
                                  'Laptop Accessories',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                              DropdownMenuItem(
                                value: 'other',
                                child: Text(
                                  'General Accessories',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedGroup = v);
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 40,
                        child: ElevatedButton.icon(
                          onPressed: _isSaving ? null : _addCategory,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            minimumSize: const Size(84, 40),
                          ),
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.add_rounded, size: 16),
                          label: const Text('Add'),
                        ),
                      ),
                    ],
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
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
                      child: Row(
                        children: [
                          Icon(
                            _statusIsError
                                ? Icons.error_outline_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 15,
                            color: _statusIsError
                                ? AppColors.danger
                                : AppColors.success,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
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
                          InkWell(
                            onTap: _dismissNotification,
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.close_rounded,
                                size: 14,
                                color: _statusIsError
                                    ? AppColors.danger
                                    : AppColors.success,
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

            const Divider(height: 1, color: AppColors.cardBorder),

            // 3. Scrollable Category Groups (Mobile, Laptop, General)
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildGroupSection(
                            'MOBILE ACCESSORIES',
                            mobileCats,
                            AppColors.primaryLight,
                            AppColors.primaryDark,
                          ),
                          const SizedBox(height: 16),
                          _buildGroupSection(
                            'LAPTOP ACCESSORIES',
                            laptopCats,
                            AppColors.surfaceSubtle,
                            AppColors.secondary,
                          ),
                          const SizedBox(height: 16),
                          _buildGroupSection(
                            'GENERAL ACCESSORIES',
                            otherCats,
                            AppColors.background,
                            AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
            ),

            const Divider(height: 1, color: AppColors.cardBorder),

            // Accessible Footer
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_categories.length} total categor${_categories.length == 1 ? 'y' : 'ies'}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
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

  Widget _buildGroupSection(
    String title,
    List<AccessoryCategory> items,
    Color chipBg,
    Color chipFg,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$title (${items.length})', style: AppTheme.tableHeaderStyle),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const Text(
            'No categories in this group.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((cat) {
              final prodCount = _countForCategory(cat);
              return Container(
                padding: const EdgeInsets.only(
                  left: 10,
                  right: 6,
                  top: 5,
                  bottom: 5,
                ),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      cat.name,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: chipFg,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Text(
                        '$prodCount',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: prodCount > 0
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Edit / Rename category',
                      child: InkWell(
                        onTap: () => _openEditCategoryDialog(cat),
                        borderRadius: BorderRadius.circular(4),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.edit_outlined,
                            size: 13.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Tooltip(
                      message: 'Delete category',
                      child: InkWell(
                        onTap: () => _confirmAndDeleteCategory(cat),
                        borderRadius: BorderRadius.circular(4),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    );
  }
}
