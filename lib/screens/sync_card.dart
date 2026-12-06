import 'package:flutter/material.dart';

import '../core/device_ids.dart';
import '../core/format.dart';
import '../core/pos_data.dart' show PosException;
import '../store.dart';
import '../sync.dart';
import '../widgets.dart';
import '../auth.dart' show FsException;

/// كارت المزامنة في الإعدادات: حالة المزامنة وتفعيلها.
class SyncCard extends StatelessWidget {
  const SyncCard({super.key, required this.store});
  final PosStore store;

  @override
  Widget build(BuildContext context) {
    final sync = store.sync;
    if (sync == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Text('المزامنة مش متاحة (Firebase مش متوصل).'),
        ),
      );
    }
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: sync.enabled ? _enabled(context, sync) : _disabled(context, sync),
        ),
      ),
    );
  }

  Widget _disabled(BuildContext context, SyncEngine sync) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'المزامنة مقفولة. البيانات دلوقتي على الجهاز ده بس. فعّلها علشان البيانات تتحفظ على Firebase '
          'وتظهر على باقي الأجهزة (وتشتغل أوفلاين وتترفع لما النت يرجع).',
          style: TextStyle(height: 1.7),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: sync.busy ? null : () => _setupDialog(context, sync),
              icon: const Icon(Icons.cloud_sync),
              label: const Text('تفعيل المزامنة'),
            ),
            OutlinedButton.icon(
              onPressed: () => runSyncDiagnosis(context, sync),
              icon: const Icon(Icons.health_and_safety),
              label: const Text('فحص الإعدادات'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _enabled(BuildContext context, SyncEngine sync) {
    final ok = sync.lastOk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(sync.lastError == null ? Icons.cloud_done : Icons.cloud_off, color: sync.lastError == null ? Colors.green : Colors.orange),
            const SizedBox(width: 8),
            Text(
              sync.busy ? 'بيزامن...' : (sync.lastError == null ? 'المزامنة شغالة' : 'المزامنة متوقفة مؤقتاً'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text('حرف الجهاز: ${sync.letter}  (فواتير الجهاز ده بتبدأ بـ ${sync.letter}-)'),
        if (sync.shopId != null) SelectableText('كود المحل: ${sync.shopId}'),
        Text('آخر مزامنة ناجحة: ${ok == null ? 'لسه' : arDateTime(ok)}'),
        Text('عمليات مستنية الرفع: ${sync.pending}'),
        if (sync.lastError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(sync.lastError!, style: const TextStyle(color: Colors.orange, height: 1.6)),
          ),
        if (sync.rejectedCount > 0) ...[
          const SizedBox(height: 8),
          Text(
            'السيرفر رفض ${sync.rejectedCount} عملية (غالباً صلاحيات). الأفضل تسحب البيانات من السيرفر علشان الأرقام تتظبط.',
            style: const TextStyle(color: Colors.red, height: 1.6),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: sync.busy ? null : sync.syncNow,
              icon: const Icon(Icons.sync),
              label: const Text('مزامنة الآن'),
            ),
            OutlinedButton.icon(
              onPressed: sync.busy ? null : () => _resync(context, sync),
              icon: const Icon(Icons.cloud_download),
              label: const Text('سحب كل البيانات من السيرفر'),
            ),
            OutlinedButton.icon(
              onPressed: () => runSyncDiagnosis(context, sync),
              icon: const Icon(Icons.health_and_safety),
              label: const Text('فحص الإعدادات'),
            ),
            TextButton(
              onPressed: sync.busy ? null : () => _disable(context, sync),
              child: const Text('إلغاء المزامنة'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _resync(BuildContext context, SyncEngine sync) async {
    final go = await confirm(
      context,
      'هيتم استبدال بيانات الجهاز ده ببيانات السيرفر، وأي عمليات لسه مترفعتش هتتمسح. اعمل نسخة احتياطية الأول. تكمل؟',
    );
    if (!go || !context.mounted) return;
    try {
      await sync.resyncFromServer();
      if (context.mounted) toast(context, 'تم سحب البيانات من السيرفر');
    } on PosException catch (e) {
      if (context.mounted) toast(context, e.message, error: true);
    } catch (_) {
      if (context.mounted) toast(context, 'تعذّر السحب. راجع النت وحاول تاني', error: true);
    }
  }

  Future<void> _disable(BuildContext context, SyncEngine sync) async {
    final go = await confirm(
      context,
      'هتتوقف المزامنة على الجهاز ده، وأي عمليات لسه مترفعتش هتتمسح من الطابور (بياناتك المحلية بتفضل). تكمل؟',
    );
    if (go) sync.disable();
  }

  Future<void> _setupDialog(BuildContext context, SyncEngine sync) async {
    final isManager = store.user?.isManager ?? false;
    final List<String> used;
    try {
      used = await sync.usedLetters();
    } on FsException catch (e) {
      if (context.mounted) {
        toast(context, e.offline ? 'محتاج اتصال بالنت لتفعيل المزامنة' : 'تعذّر الاتصال بالسيرفر (${e.code})', error: true);
      }
      return;
    } catch (_) {
      if (context.mounted) toast(context, 'تعذّر الاتصال بالسيرفر', error: true);
      return;
    }
    if (!context.mounted) return;

    final letters = deviceLetters.substring(0, 10).split('');
    var letter = letters.firstWhere((l) => !used.contains(l), orElse: () => 'A');
    var upload = isManager && used.isEmpty;
    var reclaim = false;
    final serverEmpty = used.isEmpty;

    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('تفعيل المزامنة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('اختار حرف للجهاز ده (كل جهاز بحرف مختلف):'),
                const SizedBox(height: 6),
                DropdownButton<String>(
                  value: letter,
                  items: [
                    for (final l in letters)
                      DropdownMenuItem(value: l, child: Text(used.contains(l) ? '$l (مستخدم)' : l)),
                  ],
                  onChanged: (v) => setState(() => letter = v ?? letter),
                ),
                if (used.contains(letter))
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: reclaim,
                    onChanged: (v) => setState(() => reclaim = v ?? false),
                    title: const Text('ده نفس الجهاز بعد إعادة تثبيت التطبيق'),
                  ),
                const SizedBox(height: 10),
                if (isManager && serverEmpty) ...[
                  const Text(
                    'السيرفر فاضي، فهنرفع بيانات الجهاز ده (أصناف، فواتير، عملاء...) كأول جهاز. '
                    'تأكد إن دي بياناتك الحقيقية مش بيانات تجريبية.',
                    style: TextStyle(height: 1.6),
                  ),
                ] else if (!serverEmpty) ...[
                  if (isManager)
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('سحب من السيرفر')),
                        ButtonSegment(value: true, label: Text('رفع بيانات الجهاز')),
                      ],
                      selected: {upload},
                      onSelectionChanged: (s) => setState(() => upload = s.first),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    upload
                        ? 'تحذير: السيرفر فيه بيانات بالفعل، الرفع هيتم رفضه. استخدم السحب.'
                        : 'هيتم استبدال بيانات الجهاز ده ببيانات السيرفر. اعمل نسخة احتياطية الأول لو فيه حاجة مهمة.',
                    style: const TextStyle(height: 1.6),
                  ),
                ] else
                  const Text('السيرفر لسه فاضي. اطلب من المدير يفعّل المزامنة من الجهاز الأساسي الأول.'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: (!isManager && serverEmpty) ? null : () => Navigator.pop(ctx, true),
              child: const Text('تفعيل'),
            ),
          ],
        ),
      ),
    );
    if (go != true || !context.mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('جاري إعداد المزامنة... متقفلش التطبيق')),
          ],
        ),
      ),
    );
    String? error;
    try {
      await sync.setup(letter: letter, uploadLocal: upload, reclaim: reclaim);
    } on PosException catch (e) {
      error = e.message;
    } on FsException catch (e) {
      error = e.offline ? 'مفيش اتصال بالنت' : 'خطأ من السيرفر (${e.code}). راجع قواعد Firestore';
    } catch (_) {
      error = 'تعذّر إعداد المزامنة';
    }
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    toast(context, error ?? 'تم تفعيل المزامنة', error: error != null);
  }
}


/// بيفحص إعدادات Firebase والمزامنة وبيعرض النتيجة.
Future<void> runSyncDiagnosis(BuildContext context, SyncEngine sync) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('جاري الفحص...')),
        ],
      ),
    ),
  );
  List<String> lines;
  try {
    lines = await sync.diagnose();
  } catch (e) {
    lines = ['❌ تعذّر الفحص: $e'];
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('نتيجة الفحص'),
      content: SingleChildScrollView(child: SelectableText(lines.join('\n'), style: const TextStyle(height: 1.8))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
    ),
  );
}

/// نافذة حالة المزامنة السريعة (من أيقونة السحابة في الشريط العلوي).
Future<void> showSyncStatusDialog(BuildContext context, PosStore store) async {
  final sync = store.sync;
  if (sync == null) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('حالة المزامنة'),
      content: Text(
        sync.enabled
            ? 'المزامنة شغالة. حرف الجهاز: ${sync.letter}\nعمليات مستنية الرفع: ${sync.pending}\n${sync.lastError ?? 'مفيش أخطاء'}'
            : 'المزامنة مقفولة، يعني الفواتير والبيانات على الجهاز ده بس ومش بتظهر على باقي الأجهزة.\nفعّلها من: الإعدادات ← المزامنة مع Firebase.',
        style: const TextStyle(height: 1.8),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            runSyncDiagnosis(context, sync);
          },
          child: const Text('فحص الإعدادات'),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
      ],
    ),
  );
}
