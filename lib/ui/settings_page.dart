import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import 'model_picker.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _promptCtrl;
  late final TextEditingController _maxTokCtrl;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>().settings;
    _promptCtrl = TextEditingController(text: s.systemPrompt);
    _maxTokCtrl = TextEditingController(text: s.maxTokens == 0 ? '' : '${s.maxTokens}');
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _maxTokCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.settings;

    return Scaffold(
      appBar: AppBar(title: const Text('تنظیمات')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('APIها', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text(
                'هر API سازگار با OpenAI (مسیرهای /models و /chat/completions) پشتیبانی می‌شود. آدرس را تا v1 وارد کن؛ مثلاً https://api.openai.com/v1',
              ),
              const SizedBox(height: 8),
              for (final p in s.profiles) _ProfileCard(key: ValueKey(p.id), profile: p),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: state.addProfile,
                  icon: const Icon(Icons.add),
                  label: const Text('افزودن API جدید'),
                ),
              ),
              const Divider(height: 40),
              Text('صرفه‌جویی در توکن', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text(
                'فقط چند پیام آخر ارسال می‌شود. فقط آخرین پاسخ AI با کد کامل می‌رود و پاسخ‌های قدیمی‌تر به لیست فایل + خلاصه فشرده می‌شوند. تصاویر فقط با آخرین پیام می‌روند و به ۱۶۰۰ پیکسل کوچک می‌شوند.',
              ),
              const SizedBox(height: 8),
              Text('تعداد پیام‌های تاریخچه: ${s.historyLimit}'),
              Slider(
                value: s.historyLimit.clamp(2, 30).toDouble(),
                min: 2,
                max: 30,
                divisions: 28,
                label: '${s.historyLimit}',
                onChanged: (v) {
                  s.historyLimit = v.round();
                  state.touch();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ارسال کد کل پروژه همراه هر پیام'),
                subtitle: const Text('دقیق‌تر برای ویرایش پروژه‌های چندفایلی، ولی توکن بیشتری مصرف می‌کند.'),
                value: s.sendFullProject,
                onChanged: (v) {
                  s.sendFullProject = v;
                  state.touch();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('حالت JSON اجباری (response_format)'),
                subtitle: const Text('فقط اگر API و مدل از json_object پشتیبانی می‌کنند روشن کن.'),
                value: s.jsonMode,
                onChanged: (v) {
                  s.jsonMode = v;
                  state.touch();
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _maxTokCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'حداکثر توکن خروجی (خالی = پیش‌فرض سرور)',
                  helperText: 'برای پروژه‌های بزرگ مثلاً 8000 یا بیشتر (طبق محدودیت مدل)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) {
                  s.maxTokens = int.tryParse(v) ?? 0;
                  state.touch();
                },
              ),
              const Divider(height: 40),
              Row(
                children: [
                  Expanded(
                    child: Text('پرامپت سیستم', style: Theme.of(context).textTheme.titleMedium),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      state.resetPrompt();
                      _promptCtrl.text = state.settings.systemPrompt;
                    },
                    icon: const Icon(Icons.restore),
                    label: const Text('بازنشانی به پیش‌فرض'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _promptCtrl,
                minLines: 10,
                maxLines: 24,
                style: const TextStyle(fontSize: 13, height: 1.5),
                decoration: const InputDecoration(border: OutlineInputBorder()),
                onChanged: (v) {
                  s.systemPrompt = v;
                  state.touch();
                },
              ),
              const SizedBox(height: 24),
              const Text(
                'توجه: API Key به‌صورت متن ساده در پوشه داده‌های برنامه روی همین کامپیوتر ذخیره می‌شود.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatefulWidget {
  final ApiProfile profile;
  const _ProfileCard({super.key, required this.profile});

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  late final TextEditingController _name;
  late final TextEditingController _url;
  late final TextEditingController _key;
  late final TextEditingController _model;
  bool _showKey = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _name = TextEditingController(text: p.name);
    _url = TextEditingController(text: p.baseUrl);
    _key = TextEditingController(text: p.apiKey);
    _model = TextEditingController(text: p.model);
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    final state = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final p = widget.profile;
    setState(() => _loading = true);
    final err = await state.fetchModels(p);
    if (!mounted) return;
    setState(() => _loading = false);
    _model.text = p.model;
    messenger.showSnackBar(SnackBar(
      content: Text(err ?? '${p.cachedModels.length} مدل دریافت شد.'),
    ));
  }

  Future<void> _pick() async {
    final state = context.read<AppState>();
    final p = widget.profile;
    final m = await showModelPicker(context, p);
    if (m != null) {
      state.setModel(p, m);
      _model.text = m;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final p = widget.profile;
    final active = state.settings.activeProfileId == p.id;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: active ? Theme.of(context).colorScheme.primary : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'نام', isDense: true, border: OutlineInputBorder()),
                    onChanged: (v) {
                      p.name = v;
                      state.touch();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                if (active)
                  const Chip(label: Text('فعال'))
                else
                  OutlinedButton(
                    onPressed: () => state.setActiveProfile(p.id),
                    child: const Text('فعال‌سازی'),
                  ),
                IconButton(
                  tooltip: 'حذف',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: state.settings.profiles.length <= 1 ? null : () => state.deleteProfile(p.id),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _url,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'آدرس API (Base URL)',
                hintText: 'https://api.openai.com/v1',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) {
                p.baseUrl = v;
                state.touch();
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _key,
              obscureText: !_showKey,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'API Key',
                isDense: true,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showKey = !_showKey),
                ),
              ),
              onChanged: (v) {
                p.apiKey = v;
                state.touch();
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _model,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'مدل',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) {
                      p.model = v;
                      state.touch();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: _loading ? null : _fetch,
                  icon: _loading
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.cloud_download_outlined),
                  label: const Text('دریافت لیست'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _pick,
                  icon: const Icon(Icons.list),
                  label: Text('انتخاب (${p.cachedModels.length})'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
