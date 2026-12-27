import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/network/api_client.dart';
import '../../widgets/app_feedback.dart';

class MyCustodyScreen extends StatefulWidget {
  const MyCustodyScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<MyCustodyScreen> createState() => _MyCustodyScreenState();
}

class _MyCustodyScreenState extends State<MyCustodyScreen> {
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;
  bool busy = false;

  List<Map<String, dynamic>> rows(dynamic value) =>
      value is List ? value.whereType<Map<String, dynamic>>().toList() : [];

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() { loading = true; error = null; });
    try {
      final result = await widget.api.get('/api/v1/treasury/my-custody/');
      if (result is! Map<String, dynamic>) throw ApiException('بيانات العهدة غير صالحة.');
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String dateText(DateTime d) =>
      d.year.toString().padLeft(4, '0') + '-' + d.month.toString().padLeft(2, '0') + '-' + d.day.toString().padLeft(2, '0');

  Future<void> addExpense() async {
    if (busy) return;
    setState(() => busy = true);
    Map<String, dynamic>? options;
    try {
      final result = await widget.api.get('/api/v1/treasury/my-custody/options/');
      if (result is Map<String, dynamic>) options = result;
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted || options == null) return;
    final accounts = rows(options['accounts']);
    final branches = rows(options['branches']);
    int? accountId;
    int? branchId = options['default_branch_id'] as int?;
    if (!branches.any((b) => b['id'] == branchId)) branchId = null;
    final amount = TextEditingController();
    final reason = TextEditingController();
    var date = DateTime.now();
    var submitting = false;
    String? formError;
    final key = const Uuid().v4();
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => StatefulBuilder(builder: (ctx, update) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('تسجيل مصروف من عهدتي', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                isExpanded: true, value: accountId,
                decoration: const InputDecoration(labelText: 'حساب المصروف'),
                items: accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int,
                  child: Text(a['name'].toString(), overflow: TextOverflow.ellipsis))).toList(),
                onChanged: submitting ? null : (v) => update(() => accountId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                isExpanded: true, value: branchId,
                decoration: const InputDecoration(labelText: 'الفرع المستفيد'),
                items: branches.map((b) => DropdownMenuItem<int>(value: b['id'] as int,
                  child: Text(b['name'].toString(), overflow: TextOverflow.ellipsis))).toList(),
                onChanged: submitting ? null : (v) => update(() => branchId = v),
              ),
              const SizedBox(height: 12),
              TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'المبلغ بالجنيه')),
              const SizedBox(height: 12),
              TextField(controller: reason, maxLength: 255, maxLines: 2,
                decoration: const InputDecoration(labelText: 'بيان المصروف')),
              TextButton.icon(icon: const Icon(Icons.calendar_today_outlined), label: Text(dateText(date)),
                onPressed: submitting ? null : () async {
                  final picked = await showDatePicker(context: ctx, initialDate: date,
                    firstDate: DateTime(2000), lastDate: DateTime.now());
                  if (picked != null && ctx.mounted) update(() => date = picked);
                }),
              if (formError != null) Text(formError!, style: const TextStyle(color: Colors.red)),
              FilledButton(
                onPressed: submitting ? null : () async {
                  final value = double.tryParse(amount.text.trim().replaceAll(',', '.')) ?? 0;
                  if (accountId == null || branchId == null || value <= 0 || reason.text.trim().isEmpty) {
                    update(() => formError = 'اختر الحساب والفرع وأدخل مبلغاً وبياناً صحيحين.');
                    return;
                  }
                  update(() { submitting = true; formError = null; });
                  try {
                    await widget.api.post('/api/v1/treasury/my-custody/expenses/', idempotencyKey: key, body: {
                      'account_id': accountId, 'beneficiary_branch_id': branchId,
                      'amount': value.toStringAsFixed(2), 'reason': reason.text.trim(), 'expense_date': dateText(date),
                    });
                    if (sheet.mounted) Navigator.pop(sheet);
                  } catch (e) {
                    if (ctx.mounted) update(() { submitting = false; formError = e.toString(); });
                  }
                },
                child: Text(submitting ? 'جارٍ الحفظ...' : 'حفظ للمراجعة'),
              ),
            ]),
          ),
        );
      }),
    );
    amount.dispose();
    reason.dispose();
    if (mounted) await reload();
  }

  Future<void> withdraw(int id) async {
    if (busy) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('سحب المصروف؟'),
      content: const Text('سيتم سحب الطلب قبل اعتماده وإعادة قيمته للرصيد المتاح.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('سحب الطلب')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.post('/api/v1/treasury/my-custody/expenses/' + id.toString() + '/withdraw/');
      if (mounted) await reload();
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final claims = rows(data?['claims']);
    final statement = rows(data?['statement']).reversed.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مصروفات عهدتي'), actions: [
        IconButton(onPressed: reload, icon: const Icon(Icons.refresh)),
      ]),
      floatingActionButton: data?['can_submit'] == true && (double.tryParse(data?['available_balance'].toString() ?? '') ?? 0) > 0
          ? FloatingActionButton.extended(onPressed: busy ? null : addExpense,
              icon: const Icon(Icons.add), label: const Text('تسجيل مصروف')) : null,
      body: loading && data == null ? const Center(child: CircularProgressIndicator())
          : error != null ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(error!), TextButton(onPressed: reload, child: const Text('إعادة المحاولة')),
            ]))
          : RefreshIndicator(onRefresh: reload, child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('الرصيد المتاح ' + (data?['available_balance'] ?? '0').toString() + ' ج.م',
                      style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text('الرصيد المعتمد ' + (data?['balance'] ?? '0').toString() + ' ج.م'),
                    Text('مصروفات بانتظار المراجعة ' + (data?['pending_total'] ?? '0').toString() + ' ج.م'),
                  ],
                ))),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('طلبات المصروفات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
                if (claims.isEmpty) const Text('لا توجد طلبات مصروفات حتى الآن.'),
                for (final c in claims) Card(child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(c['account_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text([c['expense_date'], c['branch_name'], c['reason'], c['status_display'], c['review_note']]
                        .where((v) => v != null && v.toString().isNotEmpty).join(' • ')),
                    Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(c['amount'].toString() + ' ج.م'),
                      if (c['status'] == 'pending') TextButton(
                        onPressed: busy ? null : () => withdraw(c['id'] as int), child: const Text('سحب')),
                    ]),
                  ]),
                )),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('كشف حركة الرصيد', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
                for (final row in statement) Card(child: ListTile(
                  title: Text(row['title'].toString()),
                  subtitle: Text([row['date'].toString().split('T').first, row['status'], row['reason']]
                      .where((v) => v != null && v.toString().isNotEmpty).join(' • ')),
                  trailing: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(row['signed_amount'].toString()),
                    Text('الرصيد ' + row['balance'].toString()),
                  ]),
                )),
              ],
            )),
    );
  }
}
