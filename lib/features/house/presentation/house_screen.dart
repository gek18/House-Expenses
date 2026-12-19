import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/midnight.dart';

import '../domain/house.dart';
import 'house_view_model.dart';
import 'house_error_text.dart';

/// The housemates, and the code that lets another one in.
class HouseScreen extends ConsumerWidget {
  const HouseScreen({required this.userId, required this.houseId, super.key});

  final String userId;
  final String houseId;

  Future<void> _copyCode(BuildContext context, String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('تم نسخ الرمز')));
  }

  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مغادرة البيت؟'),
        content: const Text('للعودة ستحتاج إلى رمز البيت.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('مغادرة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(houseViewModelProvider.notifier).leave(userId, houseId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(houseIdProvider(userId), (_, next) {
      if (next.hasValue && next.value != houseId) {
        Navigator.popUntil(context, (route) => route.isFirst);
      }
    });
    final House? house = ref.watch(houseProvider(houseId)).value;
    final action = ref.watch(houseViewModelProvider);

    return Scaffold(
      appBar: AppBar(title: Text(house?.name ?? '')),
      body: house == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (action.isLoading)
                        const LinearProgressIndicator(
                          semanticsLabel: 'جارٍ التنفيذ',
                        ),
                      if (action.hasError)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: HouseErrorText(action.error!),
                        ),
                      Panel(
                        child: Column(
                          children: [
                            const HouseMark(size: 42),
                            const SizedBox(height: 10),
                            const Text(
                              'رمز الدعوة',
                              style: TextStyle(color: Midnight.muted),
                            ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.center,
                              children: [
                                Text(
                                  house.inviteCode,
                                  textDirection: TextDirection.ltr,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(letterSpacing: 2),
                                ),
                                IconButton(
                                  tooltip: 'نسخ الرمز',
                                  color: Midnight.accent,
                                  icon: const Icon(Icons.copy),
                                  onPressed: () =>
                                      _copyCode(context, house.inviteCode),
                                ),
                              ],
                            ),
                            Text(
                              '${house.currency.label} · ${house.currency.code}',
                              style: const TextStyle(color: Midnight.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'السكان (${house.members.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final member in house.members)
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: context.ink.tile,
                            foregroundColor: member.id == userId
                                ? Midnight.accent
                                : Midnight.white,
                            child: Text(
                              member.name.isEmpty
                                  ? '؟'
                                  : member.name.characters.first,
                            ),
                          ),
                          title: Text(
                            member.id == userId
                                ? '${member.name} (أنت)'
                                : member.name,
                          ),
                        ),
                      const Divider(),
                      ListTile(
                        enabled: !action.isLoading,
                        leading: const Icon(Icons.logout),
                        textColor: Theme.of(context).colorScheme.error,
                        iconColor: Theme.of(context).colorScheme.error,
                        title: const Text('مغادرة البيت'),
                        onTap: () => _leave(context, ref),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
