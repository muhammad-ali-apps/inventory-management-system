import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/dashboard_models.dart';
import '../../../utils/constants.dart';

/// Descriptor for a single quick action button in [DashboardToolbar].
class DashboardQuickAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isPrimary;

  const DashboardQuickAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isPrimary = false,
  });
}

/// Compact, traditional desktop ERP dashboard toolbar combining active business
/// context, date range filter controls, and business-specific quick actions.
class DashboardToolbar extends StatelessWidget {
  final String title;
  final String subtitle;
  final DashboardDatePreset selectedPreset;
  final String rangeDescription;
  final ValueChanged<DashboardDatePreset> onPresetSelected;
  final VoidCallback onPickCustomRange;
  final List<DashboardQuickAction> quickActions;

  const DashboardToolbar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selectedPreset,
    required this.rangeDescription,
    required this.onPresetSelected,
    required this.onPickCustomRange,
    required this.quickActions,
  });

  @override
  Widget build(BuildContext context) {
    const presets = [
      DashboardDatePreset.today,
      DashboardDatePreset.last7Days,
      DashboardDatePreset.last30Days,
      DashboardDatePreset.thisMonth,
      DashboardDatePreset.allTime,
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final bool isWide = constraints.maxWidth >= 820;

              final titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: AppColors.accentSoft),
                        ),
                        child: Text(
                          rangeDescription,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppTheme.cardSubtitleStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              );

              final actionsBlock = Wrap(
                spacing: 8,
                runSpacing: 8,
                children: quickActions.map((action) {
                  if (action.isPrimary) {
                    return ElevatedButton.icon(
                      onPressed: action.onPressed,
                      icon: Icon(action.icon, size: 15),
                      label: Text(action.label),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 9,
                        ),
                        minimumSize: const Size(0, 34),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  }
                  return OutlinedButton.icon(
                    onPressed: action.onPressed,
                    icon: Icon(
                      action.icon,
                      size: 15,
                      color: AppColors.secondary,
                    ),
                    label: Text(action.label),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.cardBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 9,
                      ),
                      minimumSize: const Size(0, 34),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }).toList(),
              );

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: titleBlock),
                    const SizedBox(width: 14),
                    actionsBlock,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleBlock,
                  const SizedBox(height: 12),
                  actionsBlock,
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.date_range_outlined,
                size: 14,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              const Text(
                'Range:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...presets.map((preset) {
                      final active = selectedPreset == preset;
                      return _DateRangeButton(
                        label: preset.shortLabel,
                        active: active,
                        onTap: () => onPresetSelected(preset),
                      );
                    }),
                    _DateRangeButton(
                      label: selectedPreset == DashboardDatePreset.custom
                          ? 'Custom ($rangeDescription)'
                          : 'Custom...',
                      active: selectedPreset == DashboardDatePreset.custom,
                      onTap: onPickCustomRange,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DateRangeButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _DateRangeButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.secondary : AppColors.background,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: active ? AppColors.secondary : AppColors.cardBorder,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

