import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'core/format.dart';
import 'core/models.dart';
import 'core/pos_data.dart';
import 'notify_stub.dart' if (dart.library.js_interop) 'notify_web.dart' as notify;

const _alertKey = 'khalifa_pos_alert_state_v1';

String limitText(Product p, double v) => p.isBulk ? bagStockText(v, p.bagWeightKg, withTotal: true) : '${num2(v)} ${p.unitName}';

/// منطق إشعارات المخزون:
/// - الحد الأقصى: إشعار مرة واحدة لما الصنف يوصله، ولا يتكرر إلا لو نزل تحته ووصله تاني.
/// - الحد الأدنى: إشعار يومي لكل صنف تحت الحد، بعد الساعة المحددة في الإعدادات.
/// على أندرويد فيه ملخص يومي مجدول بيوصل والتطبيق مقفول. التنبيهات جوه التطبيق (الجرس) شغالة دايماً.
class AlertEngine {
  AlertEngine(this._prefs) {
    _load();
  }
  final SharedPreferences _prefs;
  final Set<int> _maxSent = {};
  final Set<int> _minSent = {};
  String _lastMinDay = '';
  String? _scheduled;
  bool _busy = false;

  void _load() {
    final raw = _prefs.getString(_alertKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _maxSent
        ..clear()
        ..addAll((m['maxSent'] as List? ?? const []).map((e) => (e as num).toInt()));
      _minSent
        ..clear()
        ..addAll((m['minSent'] as List? ?? const []).map((e) => (e as num).toInt()));
      _lastMinDay = m['lastMinDay'] as String? ?? '';
    } catch (_) {}
  }

  Future<void> _persist() =>
      _prefs.setString(_alertKey, jsonEncode({'maxSent': _maxSent.toList(), 'minSent': _minSent.toList(), 'lastMinDay': _lastMinDay}));

  Future<void> check(PosData d, {DateTime? now}) async {
    if (_busy) return;
    _busy = true;
    try {
      final s = d.settings;
      if (!s.alertsOn) {
        if (_scheduled != '' && await notify.notifyDaily('', null, s.alertHour)) _scheduled = '';
        return;
      }
      // مفيش علامة "اتبعت" إلا لو الإشعار فعلاً اتبعت (الإذن ممنوح)
      if (await notify.notifyPermission() != 'granted') return;
      final t = now ?? DateTime.now();
      var changed = false;

      // الحد الأقصى: مرة واحدة
      final highIds = {for (final p in d.products) if (p.isHigh) p.id};
      for (final id in _maxSent.where((id) => !highIds.contains(id)).toList()) {
        _maxSent.remove(id);
        changed = true;
      }
      for (final p in d.products) {
        if (p.isHigh && !_maxSent.contains(p.id)) {
          _maxSent.add(p.id);
          changed = true;
          await notify.notifyShow(
            'وصل للحد الأقصى: ${p.name}',
            'المخزون ${p.stockText} (الحد الأقصى ${limitText(p, p.maxStock)})',
            'max-${p.id}',
          );
        }
      }

      // الحد الأدنى: إشعار فوري أول ما الصنف يوصل للحد
      final lowIds = {for (final p in d.lowProducts) p.id};
      for (final id in _minSent.where((id) => !lowIds.contains(id)).toList()) {
        _minSent.remove(id);
        changed = true;
      }
      final newLow = [for (final p in d.lowProducts) if (!_minSent.contains(p.id)) p];
      for (final p in newLow) {
        _minSent.add(p.id);
        changed = true;
      }
      for (final p in newLow.take(6)) {
        await notify.notifyShow(
          'وصل للحد الأدنى: ${p.name}',
          'المتبقي ${p.stockText} (الحد الأدنى ${limitText(p, p.minStock)})',
          'min-${p.id}',
        );
      }

      // ملخص يومي مجدول بيوصل حتى لو التطبيق مقفول
      final summary = d.lowProducts.isEmpty
          ? null
          : d.lowProducts.take(5).map((p) => '${p.name}: ${p.stockText}').join('، ') +
              (d.lowProducts.length > 5 ? ' و ${d.lowProducts.length - 5} تانيين' : '');
      final key = summary == null ? '' : '${s.alertHour}|$summary';
      if (_scheduled != key && await notify.notifyDaily('أصناف تحت الحد الأدنى', summary, s.alertHour)) {
        _scheduled = key;
      }

      // الحد الأدنى: كل يوم بعد الساعة المحددة
      final today = '${t.year}-${t.month}-${t.day}';
      if (t.hour >= s.alertHour && _lastMinDay != today) {
        _lastMinDay = today;
        changed = true;
        final low = d.lowProducts;
        for (final p in low.take(6)) {
          await notify.notifyShow(
            'وصل للحد الأدنى: ${p.name}',
            'المتبقي ${p.stockText} (الحد الأدنى ${limitText(p, p.minStock)})',
            'min-${p.id}',
          );
        }
        if (low.length > 6) {
          await notify.notifyShow('أصناف أخرى وصلت للحد الأدنى', 'و ${low.length - 6} أصناف تانية، افتح التطبيق لعرضها', 'min-more');
        }
      }
      if (changed) await _persist();
    } finally {
      _busy = false;
    }
  }

  Future<String> permission() => notify.notifyPermission();
  Future<String> requestPermission() => notify.notifyRequest();
  Future<void> test() => notify.notifyShow('تجربة الإشعارات', 'الإشعارات شغالة تمام ✅', 'test');
}
