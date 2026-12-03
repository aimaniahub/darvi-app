import 'package:flutter/material.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/employee_request_model.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';

class AdminRequestsPage extends StatefulWidget {
  const AdminRequestsPage({super.key});

  @override
  State<AdminRequestsPage> createState() => _AdminRequestsPageState();
}

class _AdminRequestsPageState extends State<AdminRequestsPage> {
  String _statusFilter = 'pending';
  bool _loading = true;
  List<EmployeeRequestModel> _requests = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = AppScope.of(context).employeeRequestRepository;
      final list = await repo.getRequests(statusFilter: _statusFilter);
      if (mounted) {
        setState(() {
          _requests = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _openReviewSheet(EmployeeRequestModel req) {
    final noteCtrl = TextEditingController(text: req.adminNote ?? '');
    bool processing = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final p = req.payload;
            final items = req.items;
            final subtotal = (p['subtotal'] as num?)?.toDouble() ?? req.totalAmount;
            final discount = (p['discountTotal'] as num?)?.toDouble() ?? 0.0;
            final tax = (p['taxTotal'] as num?)?.toDouble() ?? 0.0;
            final paymentMethod = (p['paymentMethod'] as String?) ?? 'cash';
            final empNotes = p['notes'] as String?;

            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: DarviBottomSheet(
                title: req.isBill ? 'Bill Approval Request' : 'Quotation Approval Request',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DarviContentCard(
                      backgroundColor: AppColors.primaryContainer.withValues(alpha: 0.4),
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  req.referenceNo,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ),
                              DarviStatusBadge(
                                label: req.status.toUpperCase(),
                                type: req.isApproved
                                    ? DarviBadgeType.success
                                    : req.isRejected
                                        ? DarviBadgeType.error
                                        : DarviBadgeType.warning,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          DarviInfoRow(label: 'Employee', value: req.employeeName),
                          DarviInfoRow(label: 'Customer', value: req.customerName),
                          if (req.customerPhone != null && req.customerPhone!.isNotEmpty)
                            DarviInfoRow(label: 'Phone', value: req.customerPhone!),
                          DarviInfoRow(label: 'Submitted', value: AppFormatters.shortDate(req.createdAt)),
                          if (req.isBill)
                            DarviInfoRow(label: 'Payment Mode', value: paymentMethod.toUpperCase()),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Itemized Bill / Quotation UI
                    const DarviSectionHeader(title: 'ITEMIZED SUMMARY'),
                    DarviContentCard(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Column(
                        children: [
                          if (items.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('No line items attached.', style: TextStyle(color: AppColors.textSecondary)),
                            )
                          else
                            ...items.map((it) {
                              final name = (it['name'] ?? it['description'] ?? 'Item').toString();
                              final qty = (it['qty'] as num?)?.toDouble() ?? 1.0;
                              final price = (it['price'] ?? it['unitPrice'] as num?)?.toDouble() ?? 0.0;
                              final lineTotal = (it['lineTotal'] as num?)?.toDouble() ?? (qty * price);
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                          Text(
                                            '${qty.toStringAsFixed(qty == qty.roundToDouble() ? 0 : 2)} × ${Formatters.currency(price)}',
                                            style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      Formatters.currency(lineTotal),
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          const Divider(height: 16),
                          if (req.isBill) ...[
                            DarviInfoRow(label: 'Subtotal', value: Formatters.currency(subtotal)),
                            if (discount > 0)
                              DarviInfoRow(label: 'Discount', value: '-${Formatters.currency(discount)}'),
                            if (tax > 0)
                              DarviInfoRow(label: 'Tax (GST)', value: Formatters.currency(tax)),
                          ],
                          DarviInfoRow(
                            label: 'Total Amount',
                            value: Formatters.currency(req.totalAmount),
                            isPrimary: true,
                            isBold: true,
                          ),
                        ],
                      ),
                    ),

                    if (empNotes != null && empNotes.trim().isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      DarviContentCard(
                        backgroundColor: AppColors.infoContainer.withValues(alpha: 0.4),
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Text('Employee Note: $empNotes', style: const TextStyle(fontSize: 12.5)),
                      ),
                    ],

                    const SizedBox(height: AppSpacing.md),
                    DarviTextField(
                      controller: noteCtrl,
                      label: 'Admin Note / Remarks',
                      hintText: 'Add approval or rejection note for employee...',
                      maxLines: 2,
                      readOnly: !req.isPending,
                    ),

                    if (req.isPending) ...[
                      const SizedBox(height: AppSpacing.md),
                      Row(
                        children: [
                          Expanded(
                            child: DarviDestructiveButton(
                              label: 'Reject',
                              icon: DarviIcons.close,
                              onPressed: processing
                                  ? null
                                  : () async {
                                      setSheetState(() => processing = true);
                                      try {
                                        await AppScope.of(context).employeeRequestRepository.rejectRequest(
                                              req,
                                              adminNote: noteCtrl.text,
                                            );
                                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                                        _load();
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Text('Request rejected'),
                                              backgroundColor: AppColors.error,
                                            ),
                                          );
                                        }
                                      } catch (e) {
                                        setSheetState(() => processing = false);
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text('Error: $e'), backgroundColor: AppColors.error),
                                          );
                                        }
                                      }
                                    },
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: DarviPrimaryButton(
                              label: 'Accept',
                              icon: DarviIcons.checkCircle,
                              loading: processing,
                              onPressed: processing
                                  ? null
                                  : () async {
                                      setSheetState(() => processing = true);
                                      try {
                                        await AppScope.of(context).employeeRequestRepository.approveRequest(
                                              req,
                                              adminNote: noteCtrl.text,
                                            );
                                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                                        _load();
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(
                                              content: Text('Request accepted & finalized'),
                                              backgroundColor: AppColors.success,
                                            ),
                                          );
                                        }
                                      } catch (e) {
                                        setSheetState(() => processing = false);
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text('Approval failed: $e'), backgroundColor: AppColors.error),
                                          );
                                        }
                                      }
                                    },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppHeader(
        title: 'Employee Requests',
        breadcrumbs: const ['Admin'],
        subtitle: 'Approve or reject employee bills & quotations',
        actions: [
          IconButton(
            icon: const Icon(DarviIcons.refresh, size: 20),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
            child: DarviFilterChips(
              options: const ['pending', 'approved', 'rejected', 'all'],
              selectedOption: _statusFilter,
              onSelected: (val) {
                setState(() => _statusFilter = val);
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const DarviLoadingState(message: 'Loading employee requests...')
                : _error != null
                    ? DarviErrorState(message: _error!, onRetry: _load)
                    : _requests.isEmpty
                        ? DarviEmptyState(
                            icon: DarviIcons.inbox,
                            title: 'No ${_statusFilter == 'all' ? '' : _statusFilter} requests',
                            subtitle: 'Employee bill checkouts and quotations will appear here for approval.',
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              itemCount: _requests.length,
                              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                              itemBuilder: (context, index) {
                                final req = _requests[index];
                                return DarviContentCard(
                                  onTap: () => _openReviewSheet(req),
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: req.isBill
                                            ? AppColors.primaryContainer
                                            : AppColors.infoContainer,
                                        child: Icon(
                                          req.isBill ? DarviIcons.billing : DarviIcons.quotations,
                                          color: req.isBill ? AppColors.primary : AppColors.info,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.md),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    req.customerName,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                DarviStatusBadge(
                                                  label: req.status.toUpperCase(),
                                                  type: req.isApproved
                                                      ? DarviBadgeType.success
                                                      : req.isRejected
                                                          ? DarviBadgeType.error
                                                          : DarviBadgeType.warning,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${req.isBill ? "Bill" : "Quotation"} • ${req.referenceNo} • By ${req.employeeName}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                            ),
                                            if (req.adminNote != null && req.adminNote!.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                'Note: ${req.adminNote}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontSize: 11.5, color: AppColors.primaryDark),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          DarviAmountText(amount: req.totalAmount, fontSize: 14),
                                          const SizedBox(height: 4),
                                          Text(
                                            AppFormatters.shortDate(req.createdAt),
                                            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
