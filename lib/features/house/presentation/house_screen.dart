import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_name.dart';
import '../../../core/midnight.dart';

import '../domain/house.dart';
import 'house_view_model.dart';
import 'house_error_text.dart';

/// The housemates, and the code that lets another one in.
class HouseScreen extends ConsumerWidget {
  const HouseScreen({
    required this.userId,
    required this.houseId,
    required this.leaveReview,
    super.key,
  });

  final Widget leaveReview;
  final String userId;
  final String houseId;

  Future<void> _copyCode(BuildContext context, String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
    } on PlatformException {
      if (context.mounted) {
        context.notifyUser('تعذّر النسخ. استخدم زر المشاركة.');
      }
      return;
    }
    if (!context.mounted) return;
    context.notifyUser('تم نسخ الرمز');
  }

  Future<void> _share(BuildContext context, House house) async {
    final box = context.findRenderObject() as RenderBox;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text:
              'انضم إلى «${house.name}» في تطبيق «$appName». اختر «عندي رمز» وأدخل الرمز التالي\n${house.inviteCode}',
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      if (context.mounted && result.status == ShareResultStatus.unavailable) {
        context.notifyUser('المشاركة غير متاحة. انسخ الرمز بدلاً منها.');
      }
    } on Exception {
      if (context.mounted) {
        context.notifyUser('تعذّرت المشاركة. يمكنك نسخ الرمز.');
      }
    }
  }

  Future<void> _removeMember(
    BuildContext context,
    WidgetRef ref,
    Member member,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('إخراج «${member.name}» من البيت؟'),
        content: const Text(
          'ستبقى المصاريف السابقة محفوظة. يمكن للعضو الانضمام مجددًا برمز الدعوة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إخراج'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final removed = await ref
        .read(houseViewModelProvider.notifier)
        .removeMember(houseId, member.id);
    if (removed && context.mounted) {
      context.notifyUser('تم إخراج «${member.name}» من البيت');
    }
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, House house) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مغادرة البيت؟'),
        scrollable: true,
        content: house.currentMemberId == null
            ? leaveReview
            : Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  leaveReview,
                  const Text(
                    'إذا كنت آخر ساكن، سيُحذف البيت وجميع بياناته فورًا ولن تتمكّن من استعادتها.',
                  ),
                ],
              ),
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
    final House? house = ref.watch(houseProvider(houseId)).value;
    final myId = house?.currentMemberId ?? userId;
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
                            Text(
                              'رمز الدعوة',
                              style: TextStyle(color: context.ink.secondary),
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
                                  color: context.ink.highlight,
                                  icon: const Icon(Icons.copy),
                                  onPressed: () =>
                                      _copyCode(context, house.inviteCode),
                                ),
                              ],
                            ),
                            Builder(
                              builder: (ctx) => TextButton.icon(
                                onPressed: () => _share(ctx, house),
                                icon: const Icon(Icons.share_outlined),
                                label: const Text('مشاركة الدعوة'),
                              ),
                            ),
                            Text(
                              '${house.currency.label} · ${house.currency.code}',
                              style: TextStyle(color: context.ink.secondary),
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
                            foregroundColor: member.id == myId
                                ? context.ink.highlight
                                : context.ink.text,
                            child: Text(
                              member.name.isEmpty
                                  ? '؟'
                                  : member.name.characters.first,
                            ),
                          ),
                          title: Text(
                            member.id == myId
                                ? '${member.name} (أنت)'
                                : member.name,
                          ),
                          subtitle: member.id == house.ownerId
                              ? const Text('مشرف البيت')
                              : null,
                          trailing: house.ownerId == myId && member.id != myId
                              ? IconButton(
                                  tooltip: 'إخراج ${member.name} من البيت',
                                  icon: const Icon(
                                    Icons.person_remove_outlined,
                                  ),
                                  color: Theme.of(context).colorScheme.error,
                                  onPressed: action.isLoading
                                      ? null
                                      : () =>
                                            _removeMember(context, ref, member),
                                )
                              : null,
                        ),
                      const Divider(),
                      ListTile(
                        enabled: !action.isLoading,
                        leading: const Icon(Icons.logout),
                        textColor: Theme.of(context).colorScheme.error,
                        iconColor: Theme.of(context).colorScheme.error,
                        title: const Text('مغادرة البيت'),
                        onTap: () => _leave(context, ref, house),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
