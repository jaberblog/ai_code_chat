import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import 'chat_view.dart';
import 'settings_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: const [
          SizedBox(width: 270, child: _Sidebar()),
          VerticalDivider(width: 1),
          Expanded(child: ChatView()),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar();

  Future<void> _confirmDelete(BuildContext context, AppState state, ChatSession c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف گفتگو'),
        content: Text('گفتگوی «${c.title}» حذف شود؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) await state.deleteChat(c);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: state.newChat,
                icon: const Icon(Icons.add),
                label: const Text('گفتگوی جدید'),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: state.chats.length,
              itemBuilder: (context, i) {
                final c = state.chats[i];
                final busy = state.sending && state.generatingChatId == c.id;
                return ListTile(
                  dense: true,
                  selected: c.id == state.current?.id,
                  title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : IconButton(
                          tooltip: 'حذف',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => _confirmDelete(context, state, c),
                        ),
                  onTap: () => state.selectChat(c.id),
                );
              },
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('تنظیمات'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
          ),
        ],
      ),
    );
  }
}
