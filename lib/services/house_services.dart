import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_ledger.dart';

import 'ads.dart';
import 'notifications.dart';
import 'plans.dart';

class HouseServices extends ConsumerStatefulWidget {
  const HouseServices({
    super.key,
    required this.uid,
    required this.houseId,
    required this.members,
    this.billingRevision = 0,
    required this.child,
  });
  final String uid, houseId;
  final int members;
  final int billingRevision;
  final Widget child;
  @override
  ConsumerState<HouseServices> createState() => HouseServicesState();
}

class HouseServicesState extends ConsumerState<HouseServices> {
  late final ads = Ads(account: widget.uid);
  late final plans = Plans(widget.uid, widget.houseId);
  late final Alerts alerts;
  late final AppLifecycleListener lifecycle;
  bool _permissionPromptFinished = false;

  @override
  void initState() {
    super.initState();
    alerts = Alerts(
      widget.uid,
      widget.houseId,
      ledger: ref.read(ledgerProvider).account(widget.uid),
    );
    lifecycle = AppLifecycleListener(
      onPause: ads.pause,
      onResume: () {
        plans.refresh();
        ads.resume();
        alerts.syncNotifications();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      alerts.start();
      plans.addListener(_subscription);
      plans.start();
      alerts.addListener(_subscription);
    });
  }

  @override
  void didUpdateWidget(HouseServices oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.billingRevision != oldWidget.billingRevision ||
        widget.members != oldWidget.members) {
      plans.refresh();
    }
  }

  void _subscription() {
    if (!alerts.busy) _permissionPromptFinished = true;
    ads.setFree(
      _permissionPromptFinished &&
          plans.ready &&
          !plans.reviewAccess &&
          !plans.personal &&
          !plans.covered,
    );
  }

  @override
  void dispose() {
    lifecycle.dispose();
    alerts.dispose();
    plans.dispose();
    ads.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AdScope(notifier: ads, child: widget.child);

  void settings({required bool notifications}) {
    if (!notifications) plans.load();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: Text(notifications ? 'الإشعارات' : 'الاشتراكات'),
            ),
            body: SafeArea(
              child: ListenableBuilder(
                listenable: Listenable.merge([plans, alerts, ads]),
                builder: (_, _) => !mounted
                    ? const SizedBox.shrink()
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: notifications ? _alerts() : _plans(),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _alerts() => [
    if (alerts.busy) const LinearProgressIndicator(),
    if (!alerts.allowed && !alerts.busy)
      ListTile(
        title: const Text('فعّل الإشعارات من إعدادات الجهاز للسماح بوصولها'),
        trailing: TextButton(
          onPressed: () => alerts.syncNotifications(request: true),
          child: const Text('تفعيل'),
        ),
      ),
    if (alerts.failed)
      ListTile(
        title: const Text('تعذّرت مزامنة بعض الإشعارات'),
        trailing: TextButton(
          onPressed: () => alerts.syncNotifications(),
          child: const Text('إعادة المحاولة'),
        ),
      ),
    for (final a in Alert.values)
      SwitchListTile(
        title: Text(a.label),
        value: alerts.enabled.contains(a),
        onChanged: alerts.busy
            ? null
            : (_) => alerts.syncNotifications(toggle: a),
      ),
    const Text(
      'المواعيد حسب توقيت هذا الجهاز. قد يتأخر التذكير عند توفير البطارية.',
    ),
  ];

  Future<void> _confirmPlan(Plan plan) async {
    final price = plans.products[plan.id]?.price;
    if (price == null || !plans.eligible(plan, widget.members)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('اشتراك ${plan.label}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Text(
              'إزالة الإعلانات مقابل $price شهريًا. يتجدد الاشتراك تلقائيًا حتى تلغيه من المتجر.',
            ),
            if (plan.size > 1)
              Text(
                'يغطي هذا البيت فقط حتى ${plan.size} أشخاص، بدءًا بالمشتري ثم الأقدم انضمامًا. لن يرتفع السعر تلقائيًا عند انضمام ساكن جديد.',
              ),
            if (plans.ownedSize > plan.size)
              Text(
                plans.apple
                    ? 'يبدأ التخفيض عند التجديد القادم. عندها يفقد السكان خارج الباقة الجديدة تغطيتهم.'
                    : 'تقلّ التغطية فور تأكيد التغيير، ويُطبّق السعر الجديد عند التجديد القادم.',
              )
            else if (plans.ownedSize > 0)
              const Text(
                'ستحل الترقية محل باقتك الحالية. راجع المبلغ وموعد التجديد في المتجر.',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('متابعة إلى المتجر'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await plans.buy(plan, widget.members);
  }

  List<Widget> _plans() => [
    Text(
      !plans.ready
          ? 'بانتظار التحقق من حالة الاشتراك'
          : plans.reviewAccess
          ? 'وصول تجريبي بلا إعلانات في بيت المراجعة'
          : plans.covered
          ? 'تشملك باقة البيت'
          : plans.personal
          ? 'اشتراكك الشخصي فعّال'
          : 'إزالة الإعلانات',
      style: Theme.of(context).textTheme.titleLarge,
    ),
    if (plans.capacity > 0)
      Text('باقة البيت الحالية تشمل حتى ${plans.capacity} أشخاص.'),
    if (plans.otherHouse)
      const Text(
        'باقتك ما زالت مرتبطة ببيتك السابق. يمكنك إلغاء تجديدها من المتجر.',
      ),
    if (plans.otherStore)
      const Text(
        'لتغيير الباقة أو إلغائها، افتح المتجر الذي اشتريت منه الاشتراك.',
      ),
    if (plans.personal && plans.covered)
      const Text('لديك اشتراكان. يمكنك إيقاف تجديد اشتراكك الشخصي من المتجر.'),
    if (widget.members < 2)
      const Text('تتوفر باقات البيت عند وجود ساكنين على الأقل.'),
    if (plans.capacity > 0 && !plans.covered)
      const Text(
        'مقاعد باقة البيت مكتملة. يمكنك اختيار اشتراك شخصي أو طلب الترقية من المشتري.',
      ),
    if (!plans.ready)
      TextButton(
        onPressed: plans.refresh,
        child: const Text('تحديث حالة الاشتراك'),
      ),
    if (plans.loading || plans.busy) const LinearProgressIndicator(),
    if (plans.message != null) Text(plans.message!),
    if (!plans.loading && plans.products.isEmpty)
      ListTile(
        title: const Text('الباقات غير متاحة حاليًا. الأسعار المعروضة مقترحة.'),
        trailing: IconButton(
          onPressed: plans.load,
          icon: const Icon(Icons.refresh),
          tooltip: 'تحديث',
        ),
      ),
    for (final p in Plan.values)
      Card(
        child: ListTile(
          title: Text(p.label),
          subtitle: Text(
            '${p.size == 1 ? "لحسابك" : "حتى ${p.size} أشخاص"} • ${plans.products[p.id]?.price ?? p.price} شهريًا',
          ),
          trailing: TextButton(
            onPressed: plans.eligible(p, widget.members)
                ? () => _confirmPlan(p)
                : null,
            child: Text(
              p.size == 1 && plans.personal || p.size == plans.capacity
                  ? 'فعّال'
                  : plans.ownedSize > 0 && plans.ownedSize < p.size
                  ? 'ترقية'
                  : plans.buyer && p.size < plans.capacity
                  ? 'تخفيض'
                  : 'اشتراك',
            ),
          ),
        ),
      ),
    const Text(
      'يحصل المشتري على مقعد ثم السكان حسب أقدمية الانضمام. تبقى الباقة للبيت نفسه عند المغادرة، وتظهر الإعلانات لمن يتجاوز السعة.',
    ),
    const SizedBox(height: 12),
    const Text(
      'يتجدد الاشتراك شهريًا حتى إلغائه من المتجر. مغادرة البيت أو حذف الحساب لا يوقف التجديد.',
    ),
    TextButton(
      onPressed: plans.busy ? null : plans.restore,
      child: const Text('استعادة المشتريات'),
    ),
    TextButton(
      onPressed: plans.otherStore ? null : plans.manage,
      child: const Text('إدارة الاشتراكات وإلغاء التجديد'),
    ),
    Wrap(
      children: [
        TextButton(
          onPressed: () => plans.policy('privacy'),
          child: const Text('سياسة الخصوصية'),
        ),
        TextButton(
          onPressed: () => plans.policy('terms'),
          child: const Text('شروط الاستخدام'),
        ),
        TextButton(
          onPressed: () => plans.policy('support'),
          child: const Text('الدعم وحذف الحساب'),
        ),
      ],
    ),
    SwitchListTile(
      title: const Text('السماح بتخصيص الإعلانات'),
      subtitle: const Text(
        'تخضع الإعلانات أيضًا لموافقتك في إعدادات الخصوصية.',
      ),
      value: ads.personalized,
      onChanged: ads.setPersonalized,
    ),
    if (ads.privacy)
      TextButton(
        onPressed: ads.options,
        child: const Text('خيارات خصوصية الإعلانات'),
      ),
  ];
}
