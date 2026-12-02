import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../utils/constants.dart';

enum _ActiveDateField { from, to }

/// Compact, desktop-friendly custom date range popup dialog with directly
/// editable From/To date inputs synchronized with an interactive calendar.
class CustomDateRangeDialog extends StatefulWidget {
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTimeRange initialRange;

  const CustomDateRangeDialog({
    super.key,
    required this.firstDate,
    required this.lastDate,
    required this.initialRange,
  });

  static Future<DateTimeRange?> show(
    BuildContext context, {
    required DateTime firstDate,
    required DateTime lastDate,
    required DateTimeRange initialRange,
  }) {
    return showDialog<DateTimeRange>(
      context: context,
      barrierColor: AppColors.secondary.withValues(alpha: 0.42),
      builder: (ctx) => CustomDateRangeDialog(
        firstDate: firstDate,
        lastDate: lastDate,
        initialRange: initialRange,
      ),
    );
  }

  @override
  State<CustomDateRangeDialog> createState() => _CustomDateRangeDialogState();
}

class _CustomDateRangeDialogState extends State<CustomDateRangeDialog> {
  static final DateFormat _inputDateFmt = DateFormat('dd/MM/yyyy');
  static final DateFormat _monthYearFmt = DateFormat('MMMM yyyy');
  static const List<String> _weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

  late DateTime _today;
  late DateTime _startDate;
  late DateTime? _endDate;
  late DateTime _displayedMonth;

  DateTime? _hoveredDate;
  _ActiveDateField _activeField = _ActiveDateField.from;
  String? _validationError;

  late final TextEditingController _fromController;
  late final TextEditingController _toController;
  final FocusNode _fromFocus = FocusNode();
  final FocusNode _toFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _today = _dateOnly(DateTime.now());
    _startDate = _clampDate(_dateOnly(widget.initialRange.start));
    _endDate = _clampDate(_dateOnly(widget.initialRange.end));
    if (_endDate!.isBefore(_startDate)) {
      final tmp = _startDate;
      _startDate = _endDate!;
      _endDate = tmp;
    }
    _displayedMonth = DateTime(_endDate!.year, _endDate!.month, 1);

    _fromController = TextEditingController(
      text: _inputDateFmt.format(_startDate),
    );
    _toController = TextEditingController(
      text: _inputDateFmt.format(_endDate!),
    );

    _fromFocus.addListener(_onFromFocusChanged);
    _toFocus.addListener(_onToFocusChanged);
  }

  @override
  void dispose() {
    _fromFocus.removeListener(_onFromFocusChanged);
    _toFocus.removeListener(_onToFocusChanged);
    _fromFocus.dispose();
    _toFocus.dispose();
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  void _onFromFocusChanged() {
    if (_fromFocus.hasFocus) {
      setState(() {
        _activeField = _ActiveDateField.from;
        _displayedMonth = DateTime(_startDate.year, _startDate.month, 1);
      });
    } else {
      _normalizeFieldOnBlur(_ActiveDateField.from);
    }
  }

  void _onToFocusChanged() {
    if (_toFocus.hasFocus) {
      final target = _endDate ?? _startDate;
      setState(() {
        _activeField = _ActiveDateField.to;
        _displayedMonth = DateTime(target.year, target.month, 1);
      });
    } else {
      _normalizeFieldOnBlur(_ActiveDateField.to);
    }
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime _clampDate(DateTime d) {
    final first = _dateOnly(widget.firstDate);
    final last = _dateOnly(widget.lastDate);
    if (d.isBefore(first)) return first;
    if (d.isAfter(last)) return last;
    return d;
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _isDateEnabled(DateTime d) {
    final first = _dateOnly(widget.firstDate);
    final last = _dateOnly(widget.lastDate);
    return !d.isBefore(first) && !d.isAfter(last);
  }

  /// Parses flexible user date entry (DD/MM/YYYY, DD-MM-YYYY, YYYY-MM-DD, DD MMM YYYY).
  DateTime? _parseUserDate(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;

    // Numeric formats: DD/MM/YYYY or DD-MM-YYYY or DD.MM.YYYY
    final dmyMatch = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4})$')
        .firstMatch(text);
    if (dmyMatch != null) {
      final day = int.tryParse(dmyMatch.group(1)!);
      final month = int.tryParse(dmyMatch.group(2)!);
      final year = int.tryParse(dmyMatch.group(3)!);
      return _buildValidatedDate(year, month, day);
    }

    // ISO format: YYYY-MM-DD or YYYY/MM/DD
    final ymdMatch = RegExp(r'^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})$')
        .firstMatch(text);
    if (ymdMatch != null) {
      final year = int.tryParse(ymdMatch.group(1)!);
      final month = int.tryParse(ymdMatch.group(2)!);
      final day = int.tryParse(ymdMatch.group(3)!);
      return _buildValidatedDate(year, month, day);
    }

    // Named month formats: e.g. "02 Dec 2026"
    for (final pattern in const ['dd MMM yyyy', 'd MMM yyyy', 'MMM dd, yyyy']) {
      try {
        final parsed = DateFormat(pattern).parseStrict(text);
        return _dateOnly(parsed);
      } catch (_) {}
    }

    return null;
  }

  DateTime? _buildValidatedDate(int? year, int? month, int? day) {
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final candidate = DateTime(year, month, day);
    if (candidate.year != year ||
        candidate.month != month ||
        candidate.day != day) {
      return null;
    }
    return candidate;
  }

  void _syncControllers() {
    final fromText = _inputDateFmt.format(_startDate);
    if (_fromController.text != fromText) {
      _fromController.value = TextEditingValue(
        text: fromText,
        selection: TextSelection.collapsed(offset: fromText.length),
      );
    }
    final toText = _endDate != null ? _inputDateFmt.format(_endDate!) : '';
    if (_toController.text != toText) {
      _toController.value = TextEditingValue(
        text: toText,
        selection: TextSelection.collapsed(offset: toText.length),
      );
    }
  }

  void _onDateTextChanged(_ActiveDateField field, String value) {
    final parsed = _parseUserDate(value);
    if (parsed == null) {
      if (_validationError != null) {
        setState(() => _validationError = null);
      }
      return;
    }
    if (!_isDateEnabled(parsed)) {
      setState(() {
        _validationError =
            'Date must be between ${_inputDateFmt.format(widget.firstDate)} and ${_inputDateFmt.format(widget.lastDate)}';
      });
      return;
    }

    setState(() {
      _validationError = null;
      if (field == _ActiveDateField.from) {
        _startDate = parsed;
        if (_endDate != null && _endDate!.isBefore(_startDate)) {
          _endDate = _startDate;
          final toText = _inputDateFmt.format(_endDate!);
          _toController.value = TextEditingValue(
            text: toText,
            selection: TextSelection.collapsed(offset: toText.length),
          );
        }
      } else {
        _endDate = parsed;
        if (_endDate!.isBefore(_startDate)) {
          _startDate = _endDate!;
          final fromText = _inputDateFmt.format(_startDate);
          _fromController.value = TextEditingValue(
            text: fromText,
            selection: TextSelection.collapsed(offset: fromText.length),
          );
        }
      }
      _displayedMonth = DateTime(parsed.year, parsed.month, 1);
    });
  }

  void _normalizeFieldOnBlur(_ActiveDateField field) {
    final controller = field == _ActiveDateField.from
        ? _fromController
        : _toController;
    final parsed = _parseUserDate(controller.text);
    if (parsed != null && _isDateEnabled(parsed)) {
      final formatted = _inputDateFmt.format(parsed);
      if (controller.text != formatted) {
        controller.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      }
    }
  }

  DateTime get _effectiveEnd => _endDate ?? _startDate;

  int get _selectedDaysCount => _effectiveEnd.difference(_startDate).inDays + 1;

  void _onDayTapped(DateTime day) {
    if (!_isDateEnabled(day)) return;
    _fromFocus.unfocus();
    _toFocus.unfocus();

    setState(() {
      _validationError = null;
      if (_activeField == _ActiveDateField.from) {
        _startDate = day;
        _endDate = null;
        _activeField = _ActiveDateField.to;
      } else {
        if (day.isBefore(_startDate)) {
          _endDate = _startDate;
          _startDate = day;
        } else {
          _endDate = day;
        }
        _activeField = _ActiveDateField.from;
      }
      _syncControllers();
    });
  }

  bool get _canGoPrevMonth {
    final prevEnd = DateTime(_displayedMonth.year, _displayedMonth.month, 0);
    return !prevEnd.isBefore(_dateOnly(widget.firstDate));
  }

  bool get _canGoNextMonth {
    final nextStart = DateTime(
      _displayedMonth.year,
      _displayedMonth.month + 1,
      1,
    );
    return !nextStart.isAfter(_dateOnly(widget.lastDate));
  }

  void _shiftMonth(int delta) {
    setState(() {
      _displayedMonth = DateTime(
        _displayedMonth.year,
        _displayedMonth.month + delta,
        1,
      );
    });
  }

  void _jumpToYear(int year) {
    final candidate = DateTime(year, _displayedMonth.month, 1);
    final clamped = _clampDate(candidate);
    setState(() {
      _displayedMonth = DateTime(clamped.year, clamped.month, 1);
    });
  }

  void _submit() {
    final parsedFrom = _parseUserDate(_fromController.text);
    final parsedTo = _toController.text.trim().isEmpty
        ? parsedFrom
        : _parseUserDate(_toController.text);

    if (parsedFrom == null) {
      setState(() {
        _validationError = 'Enter a valid From date (DD/MM/YYYY)';
      });
      _fromFocus.requestFocus();
      return;
    }
    if (parsedTo == null) {
      setState(() {
        _validationError = 'Enter a valid To date (DD/MM/YYYY)';
      });
      _toFocus.requestFocus();
      return;
    }
    if (!_isDateEnabled(parsedFrom) || !_isDateEnabled(parsedTo)) {
      setState(() {
        _validationError =
            'Dates must be between ${_inputDateFmt.format(widget.firstDate)} and ${_inputDateFmt.format(widget.lastDate)}';
      });
      return;
    }

    final start = parsedFrom.isAfter(parsedTo) ? parsedTo : parsedFrom;
    final end = parsedFrom.isAfter(parsedTo) ? parsedFrom : parsedTo;
    Navigator.of(context).pop(DateTimeRange(start: start, end: end));
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final double dialogWidth = (screenSize.width - 32).clamp(300.0, 384.0);

    return Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      elevation: 12,
      shadowColor: AppColors.secondary.withValues(alpha: 0.18),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: dialogWidth,
          maxHeight: (screenSize.height - 48).clamp(360.0, 520.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildEditableDateRow(),
                    if (_validationError != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _validationError!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    _buildMonthHeader(),
                    const SizedBox(height: 10),
                    _buildWeekdayHeader(),
                    const SizedBox(height: 6),
                    _buildCalendarGrid(),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.cardBorder),
            _buildFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildEditableDateRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: _buildDateInputField(
            label: 'From Date',
            controller: _fromController,
            focusNode: _fromFocus,
            field: _ActiveDateField.from,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _toFocus.requestFocus(),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: Icon(
            Icons.arrow_forward_rounded,
            size: 16,
            color: AppColors.textMuted,
          ),
        ),
        Expanded(
          child: _buildDateInputField(
            label: 'To Date',
            controller: _toController,
            focusNode: _toFocus,
            field: _ActiveDateField.to,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
        ),
      ],
    );
  }

  Widget _buildDateInputField({
    required String label,
    required TextEditingController controller,
    required FocusNode focusNode,
    required _ActiveDateField field,
    required TextInputAction textInputAction,
    required ValueChanged<String> onSubmitted,
  }) {
    final bool isActive = _activeField == field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isActive ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: TextInputType.datetime,
          textInputAction: textInputAction,
          onChanged: (value) => _onDateTextChanged(field, value),
          onSubmitted: onSubmitted,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(
            hintText: 'DD/MM/YYYY',
            hintStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              color: AppColors.textMuted,
            ),
            filled: true,
            fillColor: AppColors.background,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(
                color: isActive ? AppColors.accent : AppColors.cardBorder,
                width: isActive ? 1.4 : 1,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: AppColors.accent,
                width: 1.6,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonthHeader() {
    final int minYear = widget.firstDate.year;
    final int maxYear = widget.lastDate.year;
    final years = List<int>.generate(
      maxYear - minYear + 1,
      (i) => minYear + i,
    );

    return Row(
      children: [
        _buildMonthNavButton(
          icon: Icons.chevron_left_rounded,
          enabled: _canGoPrevMonth,
          tooltip: 'Previous Month',
          onTap: () => _shiftMonth(-1),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Center(
            child: PopupMenuButton<int>(
              tooltip: 'Switch Year',
              onSelected: _jumpToYear,
              color: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              itemBuilder: (ctx) => years
                  .map(
                    (y) => PopupMenuItem<int>(
                      value: y,
                      height: 34,
                      child: Text(
                        '$y',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: y == _displayedMonth.year
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: y == _displayedMonth.year
                              ? AppColors.primary
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _monthYearFmt.format(_displayedMonth),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 3),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        _buildMonthNavButton(
          icon: Icons.chevron_right_rounded,
          enabled: _canGoNextMonth,
          tooltip: 'Next Month',
          onTap: () => _shiftMonth(1),
        ),
      ],
    );
  }

  Widget _buildMonthNavButton({
    required IconData icon,
    required bool enabled,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Icon(
            icon,
            size: 18,
            color: enabled ? AppColors.textPrimary : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildWeekdayHeader() {
    return Row(
      children: _weekdays
          .map(
            (day) => Expanded(
              child: Center(
                child: Text(
                  day,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildCalendarGrid() {
    final firstOfMonth = DateTime(
      _displayedMonth.year,
      _displayedMonth.month,
      1,
    );
    final daysInMonth = DateTime(
      _displayedMonth.year,
      _displayedMonth.month + 1,
      0,
    ).day;
    final int leadingEmpty = firstOfMonth.weekday - 1;
    final int totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;

    DateTime previewStart = _startDate;
    DateTime previewEnd = _endDate ?? _startDate;
    if (_endDate == null && _hoveredDate != null) {
      if (_hoveredDate!.isBefore(_startDate)) {
        previewStart = _hoveredDate!;
        previewEnd = _startDate;
      } else {
        previewStart = _startDate;
        previewEnd = _hoveredDate!;
      }
    }

    final rows = <Widget>[];
    for (int rowStart = 0; rowStart < totalCells; rowStart += 7) {
      final rowCells = <Widget>[];
      for (int col = 0; col < 7; col++) {
        final cellIndex = rowStart + col;
        final dayNumber = cellIndex - leadingEmpty + 1;
        if (dayNumber < 1 || dayNumber > daysInMonth) {
          rowCells.add(const Expanded(child: SizedBox(height: 34)));
          continue;
        }

        final date = DateTime(
          _displayedMonth.year,
          _displayedMonth.month,
          dayNumber,
        );
        final bool enabled = _isDateEnabled(date);
        final bool isToday = _isSameDay(date, _today);
        final bool isStart = _isSameDay(date, previewStart);
        final bool isEnd = _isSameDay(date, previewEnd);
        final bool isSingleSelected = isStart && isEnd;
        final bool isInRange =
            !date.isBefore(previewStart) && !date.isAfter(previewEnd);
        final bool isMiddle = isInRange && !isStart && !isEnd;
        final bool isHovered =
            _hoveredDate != null && _isSameDay(date, _hoveredDate!);

        rowCells.add(
          Expanded(
            child: MouseRegion(
              cursor: enabled
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onEnter: enabled
                  ? (_) => setState(() => _hoveredDate = date)
                  : null,
              onExit: enabled
                  ? (_) {
                      if (_hoveredDate != null &&
                          _isSameDay(_hoveredDate!, date)) {
                        setState(() => _hoveredDate = null);
                      }
                    }
                  : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? () => _onDayTapped(date) : null,
                child: Container(
                  height: 34,
                  margin: const EdgeInsets.symmetric(vertical: 1.5),
                  decoration: BoxDecoration(
                    color: (isMiddle ||
                            (!isSingleSelected && (isStart || isEnd)))
                        ? AppColors.primaryLight
                        : Colors.transparent,
                    borderRadius: BorderRadius.horizontal(
                      left: isStart || col == 0
                          ? const Radius.circular(8)
                          : Radius.zero,
                      right: isEnd || col == 6
                          ? const Radius.circular(8)
                          : Radius.zero,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: (isStart || isEnd)
                            ? AppColors.primary
                            : (isHovered && !isMiddle)
                            ? AppColors.surfaceSubtle
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: isToday && !(isStart || isEnd)
                            ? Border.all(color: AppColors.accent, width: 1.4)
                            : null,
                      ),
                      child: Center(
                        child: Text(
                          '$dayNumber',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: (isStart || isEnd || isToday)
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: !enabled
                                ? AppColors.textMuted.withValues(alpha: 0.45)
                                : (isStart || isEnd)
                                ? Colors.white
                                : isMiddle
                                ? AppColors.primaryDark
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      rows.add(Row(children: rowCells));
    }

    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _buildFooter() {
    final days = _selectedDaysCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              days == 1 ? '1 day' : '$days days',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            ),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 6),
          ElevatedButton(
            onPressed: _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              'Apply Range',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
