import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../image_utils.dart';
import '../models.dart';
import 'export_helpers.dart';
import 'model_picker.dart';
import 'settings_page.dart';

const TextStyle _mono = TextStyle(fontFamily: 'Consolas', fontSize: 13, height: 1.4);

class ChatView extends StatefulWidget {
  const ChatView({super.key});

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<Attachment> _atts = [];
  int _lastCount = -1;
  String? _lastChatId;

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ───────── تصاویر ─────────
  Future<void> _addImage(Uint8List bytes, String ext, {bool force = false}) async {
    final p = await processImage(bytes, ext, forceReencode: force);
    if (!mounted) return;
    setState(() => _atts.add(Attachment(p.bytes, p.ext)));
  }

  Future<void> _pickGallery() async {
    final r = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
      withData: true,
    );
    if (r == null) return;
    for (final f in r.files) {
      Uint8List? b = f.bytes;
      if (b == null && f.path != null) b = await File(f.path!).readAsBytes();
      if (b != null) await _addImage(b, (f.extension ?? 'png').toLowerCase());
    }
  }

  Future<void> _pasteImage() async {
    try {
      final img = await Pasteboard.image;
      if (img != null && img.isNotEmpty) {
        await _addImage(img, 'png', force: true);
        return;
      }
      final files = await Pasteboard.files();
      for (final path in files) {
        final ext = path.split('.').last.toLowerCase();
        if (['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'].contains(ext)) {
          await _addImage(await File(path).readAsBytes(), ext);
        }
      }
    } catch (_) {}
  }

  // ───────── ارسال ─────────
  Future<void> _send() async {
    final state = context.read<AppState>();
    final text = _ctrl.text.trim();
    if ((text.isEmpty && _atts.isEmpty) || state.sending) return;
    final atts = List<Attachment>.from(_atts);
    final messenger = ScaffoldMessenger.of(context);
    _ctrl.clear();
    setState(_atts.clear);
    final err = await state.send(text, atts);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
      if (!mounted) return;
      _ctrl.text = text;
      setState(() => _atts.addAll(atts));
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyDownEvent) {
      final key = e.logicalKey;
      if (key == LogicalKeyboardKey.keyV && HardwareKeyboard.instance.isControlPressed) {
        _pasteImage(); // اگر عکس در کلیپ‌بورد باشد اضافه می‌شود؛ پیست متن عادی ادامه دارد
        return KeyEventResult.ignored;
      }
      if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) &&
          !HardwareKeyboard.instance.isShiftPressed) {
        _send();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  // ───────── UI ─────────
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final chat = state.current;
    final generating = state.sending && state.generatingChatId == chat?.id;
    final count = (chat?.messages.length ?? 0) + (generating ? 1 : 0);
    if (count != _lastCount || chat?.id != _lastChatId) {
      _lastCount = count;
      _lastChatId = chat?.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }

    final empty = chat == null || (chat.messages.isEmpty && !generating);

    return Column(
      children: [
        const _TopBar(),
        const Divider(height: 1),
        Expanded(
          child: empty
              ? const _Welcome()
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: chat.messages.length + (generating ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == chat.messages.length) return const _StreamingBubble();
                    final m = chat.messages[i];
                    return _MessageBubble(
                      message: m,
                      isLast: i == chat.messages.length - 1,
                    );
                  },
                ),
        ),
        _composer(state),
      ],
    );
  }

  Widget _composer(AppState state) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        children: [
          if (_atts.isNotEmpty)
            SizedBox(
              height: 84,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [for (var i = 0; i < _atts.length; i++) _thumb(i)],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'افزودن تصویر از گالری',
                icon: const Icon(Icons.image_outlined),
                onPressed: _pickGallery,
              ),
              IconButton(
                tooltip: 'چسباندن تصویر از کلیپ‌بورد',
                icon: const Icon(Icons.content_paste),
                onPressed: _pasteImage,
              ),
              Expanded(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: _onKey,
                  child: TextField(
                    controller: _ctrl,
                    minLines: 1,
                    maxLines: 8,
                    decoration: InputDecoration(
                      hintText: 'درخواستت را بنویس… (Enter = ارسال، Shift+Enter = خط جدید، Ctrl+V = چسباندن عکس)',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (state.sending)
                IconButton.filled(
                  tooltip: 'توقف',
                  icon: const Icon(Icons.stop),
                  onPressed: state.cancel,
                )
              else
                IconButton.filled(
                  tooltip: 'ارسال',
                  icon: const Icon(Icons.send),
                  onPressed: _send,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _thumb(int i) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8, bottom: 8),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(_atts[i].bytes, height: 76, width: 76, fit: BoxFit.cover),
          ),
          PositionedDirectional(
            top: 0,
            end: 0,
            child: InkWell(
              onTap: () => setState(() => _atts.removeAt(i)),
              child: Container(
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                padding: const EdgeInsets.all(2),
                child: const Icon(Icons.close, size: 14, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── نوار بالا ─────────────────────────
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final chat = state.current;
    final profile = state.activeProfile;
    final project = chat?.mergedProject() ?? <ProjectFile>[];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              chat?.title ?? 'گفتگوی جدید',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (state.lastTokenEstimate > 0)
            Tooltip(
              message: 'تخمین توکن ورودی آخرین درخواست',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('≈ ${state.lastTokenEstimate} توکن', style: Theme.of(context).textTheme.bodySmall),
              ),
            ),
          PopupMenuButton<String>(
            tooltip: 'انتخاب API',
            icon: const Icon(Icons.hub_outlined),
            onSelected: state.setActiveProfile,
            itemBuilder: (_) => [
              for (final p in state.settings.profiles)
                CheckedPopupMenuItem<String>(
                  value: p.id,
                  checked: p.id == profile?.id,
                  child: Text(p.name),
                ),
            ],
          ),
          ActionChip(
            avatar: const Icon(Icons.smart_toy_outlined, size: 18),
            label: Text(
              (profile == null || profile.model.isEmpty) ? 'انتخاب مدل' : profile.model,
              textDirection: TextDirection.ltr,
            ),
            onPressed: profile == null
                ? null
                : () async {
                    final m = await showModelPicker(context, profile);
                    if (m != null) state.setModel(profile, m);
                  },
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'ذخیره پروژه در پوشه',
            icon: const Icon(Icons.folder_open_outlined),
            onPressed: project.isEmpty ? null : () => exportFolder(context, project),
          ),
          FilledButton.tonalIcon(
            onPressed: project.isEmpty ? null : () => exportZip(context, project, 'project.zip'),
            icon: const Icon(Icons.folder_zip_outlined),
            label: const Text('zip کل پروژه'),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── خوش‌آمدگویی ─────────────────────────
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final profile = state.activeProfile;
    final needsSetup = profile == null || profile.apiKey.trim().isEmpty || profile.model.trim().isEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.code, size: 56, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('چت برنامه‌نویسی با هوش مصنوعی', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'پروژه‌ات را توصیف کن؛ خروجی به‌صورت فایل‌های جداگانه نمایش داده می‌شود و می‌توانی آن را zip کنی. برای اصلاح کد می‌توانی اسکرین‌شات هم بفرستی.',
              textAlign: TextAlign.center,
            ),
            if (needsSetup) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsPage()),
                ),
                icon: const Icon(Icons.key),
                label: const Text('تنظیم API و مدل'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── حباب‌ها ─────────────────────────
class _StreamingBubble extends StatelessWidget {
  const _StreamingBubble();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 12),
              Text('در حال دریافت پاسخ… ${state.streamedChars} کاراکتر'),
              const SizedBox(width: 12),
              TextButton(onPressed: state.cancel, child: const Text('لغو')),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isLast;
  const _MessageBubble({required this.message, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isUser = message.role == 'user';

    Widget content;
    Color color;
    if (isUser) {
      color = cs.primaryContainer;
      content = _userContent(context);
    } else if (message.isError) {
      color = cs.errorContainer;
      content = _errorContent(context);
    } else {
      color = cs.surfaceContainerHigh;
      content = _assistantContent(context);
    }

    return Align(
      alignment: isUser ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
          child: content,
        ),
      ),
    );
  }

  Widget _userContent(BuildContext context) {
    final storage = context.read<AppState>().storage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (message.images.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in message.images)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      storage.imageFile(name),
                      height: 120,
                      errorBuilder: (_, __, ___) => const SizedBox(
                        height: 120,
                        width: 120,
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (message.text.isNotEmpty) SelectableText(message.text),
      ],
    );
  }

  Widget _errorContent(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: cs.onErrorContainer, size: 18),
            const SizedBox(width: 6),
            Flexible(child: SelectableText(message.text, style: TextStyle(color: cs.onErrorContainer))),
          ],
        ),
        if (isLast)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final err = await context.read<AppState>().retry();
                if (err != null) messenger.showSnackBar(SnackBar(content: Text(err)));
              },
              icon: const Icon(Icons.refresh),
              label: const Text('تلاش دوباره'),
            ),
          ),
      ],
    );
  }

  Widget _assistantContent(BuildContext context) {
    final p = message.parsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (message.truncated)
          const _Warn('پاسخ به‌خاطر سقف طول خروجی ناقص ماند. «حداکثر توکن خروجی» را در تنظیمات افزایش بده.'),
        if (p.ok) ...[
          if (p.summary.isNotEmpty) SelectableText(p.summary),
          if (p.files.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${p.files.length} فایل', style: const TextStyle(fontWeight: FontWeight.bold)),
            for (final f in p.files) _FileTile(file: f),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => exportZip(context, p.files, 'ai_code.zip'),
                  icon: const Icon(Icons.download),
                  label: const Text('دانلود zip این پاسخ'),
                ),
                OutlinedButton.icon(
                  onPressed: () => exportFolder(context, p.files),
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('ذخیره در پوشه'),
                ),
              ],
            ),
          ],
        ] else ...[
          if (!message.truncated) const _Warn('خروجی JSON معتبر نبود؛ متن خام نمایش داده می‌شود.'),
          SelectableText(message.text),
          TextButton.icon(
            onPressed: () => Clipboard.setData(ClipboardData(text: message.text)),
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('کپی متن'),
          ),
        ],
      ],
    );
  }
}

class _Warn extends StatelessWidget {
  final String text;
  const _Warn(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.orange.withOpacity(0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  final ProjectFile file;
  const _FileTile({required this.file});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.description_outlined),
        title: Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(file.path, style: _mono),
          ),
        ),
        subtitle: file.description.isEmpty
            ? null
            : Text(file.description, maxLines: 2, overflow: TextOverflow.ellipsis),
        children: [
          if (file.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SelectableText(file.description),
              ),
            ),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 380),
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: SelectableText(file.code, style: _mono),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: file.code));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('کد کپی شد.'), duration: Duration(seconds: 1)),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('کپی کد'),
            ),
          ),
        ],
      ),
    );
  }
}
