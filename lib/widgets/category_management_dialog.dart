import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../models/compatibility_models.dart';
import '../utils/constants.dart';

/// Dialog for managing Mobile & Laptop Accessory categories stored in SQLite
/// (`accessory_categories` table).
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

  List<AccessoryCategory> _categories = [];
  String _selectedGroup = 'mobile';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    setState(() => _isLoading = true);
    final list = await _compatRepo.getCategories();
    if (!mounted) return;
    setState(() {
      _categories = list;
      _isLoading = false;
    });
  }

  Future<void> _addCategory() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    await _compatRepo.addCategory(name, _selectedGroup);
    _nameController.clear();
    await _loadCategories();
    widget.onChanged();
  }

  Future<void> _deleteCategory(AccessoryCategory category) async {
    if (category.id == null) return;
    await _compatRepo.deleteCategory(category.id!);
    await _loadCategories();
    widget.onChanged();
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
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
        child: Column(
          children: [
            // Header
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
                          'Organize Mobile Accessories and Laptop Accessories categories',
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
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Add New Category Bar
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _nameController,
                        onSubmitted: (_) => _addCategory(),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                        decoration: const InputDecoration(
                          hintText:
                              'New category name (e.g. Camera Lens Protectors)',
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
                          if (v != null) setState(() => _selectedGroup = v);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 40,
                    child: ElevatedButton.icon(
                      onPressed: _addCategory,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add'),
                    ),
                  ),
                ],
              ),
            ),

            const Divider(height: 1, color: AppColors.cardBorder),

            // Category Groups List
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
                          if (otherCats.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            _buildGroupSection(
                              'GENERAL ACCESSORIES',
                              otherCats,
                              AppColors.background,
                              AppColors.textSecondary,
                            ),
                          ],
                        ],
                      ),
                    ),
            ),

            const Divider(height: 1, color: AppColors.cardBorder),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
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
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => _deleteCategory(cat),
                      borderRadius: BorderRadius.circular(4),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.close_rounded,
                          size: 14,
                          color: AppColors.textMuted,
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
