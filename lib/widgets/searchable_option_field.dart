import 'package:flutter/material.dart';

String _normalize(String text) => text.toLowerCase().trim()
    .replaceAll(RegExp(r'[\u064b-\u065f\u0670]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');

class SearchableOptionField<T> extends StatelessWidget {
  const SearchableOptionField({
    super.key, required this.label, required this.options, required this.value,
    required this.onChanged,
  });

  final String label;
  final Map<T, String> options;
  final T? value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = options[value];
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onChanged == null || options.isEmpty ? null : () async {
        final result = await showModalBottomSheet<T>(
          context: context, isScrollControlled: true, useSafeArea: true,
          builder: (_) => _OptionSheet<T>(label: label, options: options, selected: value),
        );
        if (result != null && context.mounted) onChanged?.call(result);
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.search_rounded), isDense: true),
        child: Text(selected ?? 'ابحث واختر', overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _OptionSheet<T> extends StatefulWidget {
  const _OptionSheet({required this.label, required this.options, required this.selected});
  final String label;
  final Map<T, String> options;
  final T? selected;

  @override
  State<_OptionSheet<T>> createState() => _OptionSheetState<T>();
}

class _OptionSheetState<T> extends State<_OptionSheet<T>> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final q = _normalize(query);
    final entries = widget.options.entries.where((e) => _normalize(e.value).contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(widget.label, style: Theme.of(context).textTheme.titleLarge)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(autofocus: true, onChanged: (v) => setState(() => query = v),
              decoration: const InputDecoration(hintText: 'ابحث بالاسم', prefixIcon: Icon(Icons.search)))),
          Expanded(child: entries.isEmpty
            ? const Center(child: Text('لا توجد نتائج مطابقة'))
            : ListView.builder(itemCount: entries.length, itemBuilder: (context, index) {
                final entry = entries[index];
                return ListTile(title: Text(entry.value),
                  trailing: entry.key == widget.selected ? const Icon(Icons.check_rounded) : null,
                  onTap: () => Navigator.pop(context, entry.key));
              })),
        ]),
      ),
    );
  }
}
