import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/network/api_client.dart';

int? draftInt(dynamic value) => value is int ? value : int.tryParse(value?.toString() ?? '');

class DocumentDraftStore {
  final ApiClient api;
  const DocumentDraftStore(this.api);

  Future<Map<String, dynamic>> save(String kind, Map<String, dynamic> payload, {String? id}) async {
    final response = await api.post(
      id == null ? '/api/v1/drafts/' : '/api/v1/drafts/$id/',
      idempotencyKey: const Uuid().v4(),
      body: {'kind': kind, 'payload': payload},
    );
    return Map<String, dynamic>.from(response as Map);
  }

  Future<void> submit(String id, Map<String, dynamic> payload) async {
    await api.post('/api/v1/drafts/$id/submit/', idempotencyKey: const Uuid().v4(),
        body: {'payload': payload});
  }

  Future<List<Map<String, dynamic>>> list(String kind) async {
    final result = <Map<String, dynamic>>[];
    int page = 1;
    while (true) {
      final response = await api.get('/api/v1/drafts/', queryParams: {'kind': kind, 'page': page});
      if (response is! Map) break;
      result.addAll((response['results'] as List? ?? const []).whereType<Map<String, dynamic>>());
      if (response['has_next'] != true) break;
      page++;
    }
    return result;
  }

  Future<Map<String, dynamic>> detail(String id) async {
    final response = await api.get('/api/v1/drafts/$id/');
    return Map<String, dynamic>.from(response as Map);
  }
}

Future<Map<String, dynamic>?> pickDocumentDraft(BuildContext context, ApiClient api, String kind) async {
  final store = DocumentDraftStore(api);
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context, isScrollControlled: true, useSafeArea: true,
    builder: (sheet) {
      var future = store.list(kind);
      return StatefulBuilder(builder: (ctx, update) => Padding(
        padding: const EdgeInsets.all(20),
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .65,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('المسودات المحفوظة', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('اختر مسودة لفتحها وتعديلها. لم يتم تنفيذها بعد.'),
            const Divider(),
            Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (ctx, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: TextButton(onPressed: () => update(() => future = store.list(kind)),
                      child: const Text('تعذر التحميل، أعد المحاولة')));
                }
                final rows = snapshot.data ?? const [];
                if (rows.isEmpty) return const Center(child: Text('لا توجد مسودات محفوظة'));
                return ListView.builder(itemCount: rows.length, itemBuilder: (_, index) {
                  final row = rows[index];
                  return ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('مسودة محفوظة'),
                    subtitle: Text(row['updated_at']?.toString().split('T').first ?? ''),
                    onTap: () => Navigator.pop(sheet, row),
                  );
                });
              },
            )),
          ]),
        ),
      ));
    },
  );
}
