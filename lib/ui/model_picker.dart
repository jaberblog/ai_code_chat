import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';

Future<String?> showModelPicker(BuildContext context, ApiProfile profile) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ModelPickerDialog(profile: profile),
  );
}

class _ModelPickerDialog extends StatefulWidget {
  final ApiProfile profile;
  const _ModelPickerDialog({required this.profile});

  @override
  State<_ModelPickerDialog> createState() => _ModelPickerDialogState();
}

class _ModelPickerDialogState extends State<_ModelPickerDialog> {
  final _filter = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.profile.cachedModels.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final state = context.read<AppState>();
    setState(() {
      _loading = true;
      _error = null;
    });
    final err = await state.fetchModels(widget.profile);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _filter.text.trim().toLowerCase();
    final all = widget.profile.cachedModels;
    final filtered = q.isEmpty ? all : all.where((m) => m.toLowerCase().contains(q)).toList();
    final showCustom = q.isNotEmpty && !all.contains(_filter.text.trim());

    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('انتخاب مدل')),
          IconButton(
            tooltip: 'به‌روزرسانی لیست از سرور',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _filter,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'جستجو یا تایپ نام مدل…',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            Expanded(
              child: ListView(
                children: [
                  if (showCustom)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.edit_outlined),
                      title: Text('استفاده از «${_filter.text.trim()}»'),
                      onTap: () => Navigator.pop(context, _filter.text.trim()),
                    ),
                  for (final m in filtered)
                    ListTile(
                      dense: true,
                      selected: m == widget.profile.model,
                      title: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Align(alignment: Alignment.centerLeft, child: Text(m)),
                      ),
                      onTap: () => Navigator.pop(context, m),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('بستن')),
      ],
    );
  }
}
