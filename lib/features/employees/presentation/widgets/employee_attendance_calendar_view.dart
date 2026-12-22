import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/supabase_client_provider.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/widgets/widgets.dart';

class EmployeeAttendanceCalendarView extends StatefulWidget {
  const EmployeeAttendanceCalendarView({
    super.key,
    required this.holidays,
    required this.leaves,
    required this.onApplyLeave,
  });

  final List<HolidayModel> holidays;
  final List<LeaveRequestModel> leaves;
  final VoidCallback onApplyLeave;

  @override
  State<EmployeeAttendanceCalendarView> createState() =>
      _EmployeeAttendanceCalendarViewState();
}

class _EmployeeAttendanceCalendarViewState
    extends State<EmployeeAttendanceCalendarView> {
  static const List<int> _years = [2025, 2026, 2027, 2028];
  static const List<String> _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selectedDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );
  Map<String, _DayAttendanceRecord> _recordsByDate = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMonth());
  }

  Future<void> _loadMonth() async {
    setState(() => _loading = true);
    try {
      final empId = context.read<AppCubit>().state.session?.userId;
      if (empId == null) {
        if (mounted) {
          setState(() {
            _recordsByDate = {};
            _loading = false;
          });
        }
        return;
      }

      final monthStart = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
      final monthEnd = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0);
      final startStr = '${monthStart.year}-${monthStart.month.toString().padLeft(2, '0')}-01';
      final endStr = '${monthEnd.year}-${monthEnd.month.toString().padLeft(2, '0')}-${monthEnd.day.toString().padLeft(2, '0')}';

      final rows = await SupabaseClientProvider.client
          .from('attendances')
          .select('attendance_date, status, check_in, check_out')
          .eq('employee_id', empId)
          .gte('attendance_date', startStr)
          .lte('attendance_date', endStr);

      final map = <String, _DayAttendanceRecord>{};
      for (final r in rows) {
        final dateStr = r['attendance_date']?.toString() ?? '';
        if (dateStr.isEmpty) continue;
        final status = r['status']?.toString() ?? 'absent';
        final rawIn = r['check_in'];
        DateTime? checkIn;
        if (rawIn is String) {
          checkIn = DateTime.tryParse(rawIn);
        } else if (rawIn is int && rawIn > 0) {
          checkIn = DateTime.fromMillisecondsSinceEpoch(
              rawIn > 100000000000 ? rawIn : rawIn * 1000);
        }
        map[dateStr] = _DayAttendanceRecord(status: status, checkIn: checkIn);
      }

      if (mounted) {
        setState(() {
          _recordsByDate = map;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setMonthYear(int year, int month) {
    final clampedYear = year.clamp(_years.first, _years.last);
    setState(() {
      _focusedMonth = DateTime(clampedYear, month);
      _selectedDate = null;
    });
    _loadMonth();
  }

  void _changeMonth(int delta) {
    final next = DateTime(_focusedMonth.year, _focusedMonth.month + delta);
    if (next.year < _years.first || next.year > _years.last) return;
    setState(() {
      _focusedMonth = next;
      _selectedDate = null;
    });
    _loadMonth();
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _focusedMonth = DateTime(now.year, now.month);
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
    _loadMonth();
  }

  HolidayModel? _findPublicHoliday(DateTime day) {
    final dayStr = DateFormat('yyyy-MM-dd').format(day);
    for (final h in widget.holidays) {
      if (h.date == dayStr) return h;
      final parsed = DateTime.tryParse(h.date);
      if (parsed != null &&
          parsed.year == day.year &&
          parsed.month == day.month &&
          parsed.day == day.day) {
        return h;
      }
    }
    return null;
  }

  List<HolidayModel> _holidaysForFocusedMonth() {
    final list = widget.holidays.where((h) {
      final parsed = DateTime.tryParse(h.date);
      if (parsed == null) return false;
      return parsed.year == _focusedMonth.year &&
          parsed.month == _focusedMonth.month;
    }).toList();
    list.sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final daysInMonth =
        DateUtils.getDaysInMonth(_focusedMonth.year, _focusedMonth.month);
    final firstWeekday =
        DateTime(_focusedMonth.year, _focusedMonth.month, 1).weekday; // 1=Mon
    final leadingEmpty = firstWeekday - 1;

    int presentCount = 0;
    int absentCount = 0;
    int publicHolidayCount = 0;
    int weeklyOffCount = 0;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    for (int d = 1; d <= daysInMonth; d++) {
      final date = DateTime(_focusedMonth.year, _focusedMonth.month, d);
      final key = DateFormat('yyyy-MM-dd').format(date);
      final rec = _recordsByDate[key];
      final pubHoliday = _findPublicHoliday(date);
      final isSunday = date.weekday == DateTime.sunday;

      if (pubHoliday != null) {
        publicHolidayCount++;
      } else if (isSunday) {
        weeklyOffCount++;
      } else if (rec?.status == 'present') {
        presentCount++;
      } else if (rec?.status == 'absent' ||
          (rec == null && date.isBefore(today))) {
        absentCount++;
      }
    }

    final empId = context.watch<AppCubit>().state.session?.userId;
    final myLeaves = empId != null
        ? widget.leaves.where((l) => l.employeeId == empId).toList()
        : <LeaveRequestModel>[];
    final monthHolidays = _holidaysForFocusedMonth();
    final isWide = MediaQuery.of(context).size.width >= 960;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact Summary Strip
          AppStatGrid(
            minTileWidth: 115,
            children: [
              AppStatCard(
                title: 'Present',
                value: '$presentCount',
                icon: TablerIcons.userCheck,
                accentColor: AppColors.success,
              ),
              AppStatCard(
                title: 'Absent',
                value: '$absentCount',
                icon: TablerIcons.userX,
                accentColor: AppColors.error,
              ),
              AppStatCard(
                title: 'Public Holidays',
                value: '$publicHolidayCount',
                icon: TablerIcons.confetti,
                accentColor: const Color(0xFF5E35B1),
              ),
              AppStatCard(
                title: 'Weekly Offs',
                value: '$weeklyOffCount',
                icon: TablerIcons.calendarEvent,
                accentColor: Colors.grey.shade600,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: _buildCalendarCard(
                    leadingEmpty: leadingEmpty,
                    daysInMonth: daysInMonth,
                    today: today,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildMonthHolidaysCard(monthHolidays),
                      const SizedBox(height: AppSpacing.md),
                      _buildNotationsInfoCard(),
                      const SizedBox(height: AppSpacing.md),
                      _buildLeavesCard(myLeaves),
                    ],
                  ),
                ),
              ],
            )
          else ...[
            _buildCalendarCard(
              leadingEmpty: leadingEmpty,
              daysInMonth: daysInMonth,
              today: today,
            ),
            const SizedBox(height: AppSpacing.md),
            _buildMonthHolidaysCard(monthHolidays),
            const SizedBox(height: AppSpacing.md),
            _buildNotationsInfoCard(),
            const SizedBox(height: AppSpacing.md),
            _buildLeavesCard(myLeaves),
          ],
        ],
      ),
    );
  }

  Widget _buildCalendarCard({
    required int leadingEmpty,
    required int daysInMonth,
    required DateTime today,
  }) {
    final availableYears = _years.contains(_focusedMonth.year)
        ? _years
        : ([..._years, _focusedMonth.year]..sort());

    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact Month & Year Dropdown Header
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(TablerIcons.chevronLeft, size: 18),
                    tooltip: 'Previous Month',
                    onPressed: () => _changeMonth(-1),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _focusedMonth.month,
                        isDense: true,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                        items: List.generate(12, (idx) {
                          return DropdownMenuItem<int>(
                            value: idx + 1,
                            child: Text(_monthNames[idx]),
                          );
                        }),
                        onChanged: (m) {
                          if (m != null) _setMonthYear(_focusedMonth.year, m);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _focusedMonth.year,
                        isDense: true,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                        items: availableYears.map((y) {
                          return DropdownMenuItem<int>(
                            value: y,
                            child: Text('$y'),
                          );
                        }).toList(),
                        onChanged: (y) {
                          if (y != null) _setMonthYear(y, _focusedMonth.month);
                        },
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(TablerIcons.chevronRight, size: 18),
                    tooltip: 'Next Month',
                    onPressed: () => _changeMonth(1),
                  ),
                ],
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  side: const BorderSide(color: AppColors.border),
                ),
                onPressed: _jumpToToday,
                icon: const Icon(TablerIcons.calendarDot, size: 15),
                label: const Text('Today', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Compact Legend Strip
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _legendChip(const Color(0xFF2E7D32), const Color(0xFFE8F5E9), 'P', 'Present'),
              _legendChip(const Color(0xFFC62828), const Color(0xFFFFEBEE), 'A', 'Absent'),
              _legendChip(Colors.amber.shade800, Colors.amber.shade50, 'L', 'Leave'),
              _legendChip(const Color(0xFF5E35B1), const Color(0xFFEDE7F6), 'PH', 'Public Holiday'),
              _legendChip(Colors.grey.shade700, Colors.grey.shade200, 'WO', 'Sunday Off'),
            ],
          ),
          const SizedBox(height: 10),

          // Weekday Header
          const Row(
            children: [
              _WeekdayHeader('Mon'),
              _WeekdayHeader('Tue'),
              _WeekdayHeader('Wed'),
              _WeekdayHeader('Thu'),
              _WeekdayHeader('Fri'),
              _WeekdayHeader('Sat'),
              _WeekdayHeader('Sun', isSunday: true),
            ],
          ),
          const SizedBox(height: 6),

          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: leadingEmpty + daysInMonth,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 1.15,
              ),
              itemBuilder: (context, index) {
                if (index < leadingEmpty) {
                  return const SizedBox.shrink();
                }
                final dayNum = index - leadingEmpty + 1;
                final date =
                    DateTime(_focusedMonth.year, _focusedMonth.month, dayNum);
                final key = DateFormat('yyyy-MM-dd').format(date);
                final rec = _recordsByDate[key];
                final pubHoliday = _findPublicHoliday(date);
                final isSunday = date.weekday == DateTime.sunday;
                final isToday = date.year == today.year &&
                    date.month == today.month &&
                    date.day == today.day;
                final isSelected = _selectedDate != null &&
                    _selectedDate!.year == date.year &&
                    _selectedDate!.month == date.month &&
                    _selectedDate!.day == date.day;

                Color bg = Colors.white;
                Color border = AppColors.border;
                Color textCol = AppColors.textPrimary;
                String? notation;
                String tooltipMsg;

                if (pubHoliday != null) {
                  bg = const Color(0xFFEDE7F6);
                  border = const Color(0xFF5E35B1);
                  textCol = const Color(0xFF4527A0);
                  notation = 'PH';
                  tooltipMsg = 'Public Holiday: ${pubHoliday.name}';
                } else if (isSunday) {
                  bg = Colors.grey.shade200;
                  border = Colors.grey.shade400;
                  textCol = Colors.grey.shade700;
                  notation = 'WO';
                  tooltipMsg = 'Sunday Weekly Off';
                } else if (rec?.status == 'present') {
                  bg = const Color(0xFFE8F5E9);
                  border = const Color(0xFF2E7D32);
                  textCol = const Color(0xFF1B5E20);
                  notation = rec?.checkIn != null
                      ? DateFormat('HH:mm').format(rec!.checkIn!)
                      : 'P';
                  tooltipMsg = rec?.checkIn != null
                      ? 'Present • In: ${DateFormat('hh:mm a').format(rec!.checkIn!)}'
                      : 'Present';
                } else if (rec?.status == 'on_leave') {
                  bg = Colors.amber.shade50;
                  border = Colors.amber.shade800;
                  textCol = Colors.amber.shade900;
                  notation = 'L';
                  tooltipMsg = 'On Approved Leave';
                } else if (rec?.status == 'absent' ||
                    (rec == null && date.isBefore(today))) {
                  bg = const Color(0xFFFFEBEE);
                  border = const Color(0xFFC62828);
                  textCol = const Color(0xFFB71C1C);
                  notation = 'A';
                  tooltipMsg = 'Absent';
                } else {
                  tooltipMsg = 'Upcoming Working Day';
                }

                return Tooltip(
                  message: tooltipMsg,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _selectedDate = date),
                    child: Container(
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isToday
                              ? AppColors.primary
                              : isSelected
                                  ? AppColors.primaryDark
                                  : border,
                          width: (isToday || isSelected) ? 2 : 1,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$dayNum',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: textCol,
                            ),
                          ),
                          if (notation != null) ...[
                            const SizedBox(height: 1),
                            Text(
                              notation,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                color: textCol,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),

          if (_selectedDate != null) ...[
            const SizedBox(height: 10),
            _buildSelectedDayBanner(_selectedDate!, today),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedDayBanner(DateTime date, DateTime today) {
    final key = DateFormat('yyyy-MM-dd').format(date);
    final rec = _recordsByDate[key];
    final pubHoliday = _findPublicHoliday(date);
    final isSunday = date.weekday == DateTime.sunday;

    String statusLabel;
    Color accent;
    IconData icon;

    if (pubHoliday != null) {
      statusLabel =
          'Public Holiday: ${pubHoliday.name}${pubHoliday.isOptional ? " (Optional)" : ""}';
      accent = const Color(0xFF5E35B1);
      icon = TablerIcons.confetti;
    } else if (isSunday) {
      statusLabel = 'Weekly Off (Sunday)';
      accent = Colors.grey.shade700;
      icon = TablerIcons.calendarEvent;
    } else if (rec?.status == 'present') {
      statusLabel = rec?.checkIn != null
          ? 'Present • Clocked in at ${DateFormat('hh:mm a').format(rec!.checkIn!)}'
          : 'Present';
      accent = AppColors.success;
      icon = TablerIcons.userCheck;
    } else if (rec?.status == 'on_leave') {
      statusLabel = 'Approved Leave';
      accent = Colors.amber.shade800;
      icon = TablerIcons.calendarOff;
    } else if (rec?.status == 'absent' || (rec == null && date.isBefore(today))) {
      statusLabel = 'Absent (No attendance record)';
      accent = AppColors.error;
      icon = TablerIcons.userX;
    } else {
      statusLabel = 'Upcoming Working Day';
      accent = AppColors.primary;
      icon = TablerIcons.calendar;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${DateFormat('EEE, dd MMM yyyy').format(date)} — $statusLabel',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthHolidaysCard(List<HolidayModel> monthHolidays) {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(TablerIcons.confetti, size: 18, color: Color(0xFF5E35B1)),
              const SizedBox(width: 8),
              Text(
                'Public Holidays (${DateFormat('MMM yyyy').format(_focusedMonth)})',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (monthHolidays.isEmpty)
            const Text(
              'No public holidays in this month (Sundays are weekly offs).',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            )
          else
            ...monthHolidays.map((h) {
              final dt = DateTime.tryParse(h.date);
              final dateLabel = dt != null ? DateFormat('dd MMM').format(dt) : h.date;
              final dayLabel = dt != null ? DateFormat('EEE').format(dt) : '';
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE7F6),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF5E35B1).withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '$dateLabel ($dayLabel)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4527A0),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        h.name,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (h.isOptional)
                      const DarviStatusBadge(
                        label: 'Optional',
                        type: DarviBadgeType.warning,
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildNotationsInfoCard() {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(TablerIcons.infoCircle, size: 18, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                'Calendar Notations & Info',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _notationRow('P / HH:mm', const Color(0xFF2E7D32), const Color(0xFFE8F5E9),
              'Present — Clocked in for the day (shows check-in time).'),
          _notationRow('A', const Color(0xFFC62828), const Color(0xFFFFEBEE),
              'Absent — No attendance or leave logged on a working day.'),
          _notationRow('L', Colors.amber.shade800, Colors.amber.shade50,
              'Leave — Approved leave request for that date.'),
          _notationRow('PH', const Color(0xFF5E35B1), const Color(0xFFEDE7F6),
              'Public Holiday — Karnataka & National gazetted holidays (tap date for name).'),
          _notationRow('WO', Colors.grey.shade700, Colors.grey.shade200,
              'Weekly Off — Regular Sunday holiday.'),
          const SizedBox(height: 4),
          const Text(
            'Tip: Tap any date on the calendar to view full status, check-in time, or holiday details. Blue outline marks Today.',
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  Widget _notationRow(String code, Color border, Color bg, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: border, width: 1.2),
            ),
            child: Text(
              code,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: border),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              description,
              style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeavesCard(List<LeaveRequestModel> myLeaves) {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'My Leave Requests',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
              ),
              AppButton.primary(
                label: 'Apply Leave',
                icon: TablerIcons.calendarOff,
                onPressed: widget.onApplyLeave,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (myLeaves.isEmpty)
            const Text(
              'No leave requests submitted.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
            )
          else
            ...myLeaves.map((l) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${l.leaveType.toUpperCase()} (${DateFormat('dd MMM').format(l.startDate)} - ${DateFormat('dd MMM').format(l.endDate)})',
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  subtitle: Text(l.reason ?? ''),
                  trailing: DarviStatusBadge(
                    label: l.status.toUpperCase(),
                    type: l.status == 'approved'
                        ? DarviBadgeType.success
                        : l.status == 'rejected'
                            ? DarviBadgeType.error
                            : DarviBadgeType.warning,
                  ),
                )),
        ],
      ),
    );
  }

  Widget _legendChip(Color border, Color bg, String code, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: border, width: 1.2),
          ),
          child: Text(
            code,
            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: border),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader(this.label, {this.isSunday = false});
  final String label;
  final bool isSunday;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isSunday ? AppColors.error.withValues(alpha: 0.75) : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _DayAttendanceRecord {
  const _DayAttendanceRecord({required this.status, this.checkIn});
  final String status;
  final DateTime? checkIn;
}
