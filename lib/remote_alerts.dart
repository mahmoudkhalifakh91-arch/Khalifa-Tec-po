/// إرسال أحداث المخزون لسيرفر Supabase، والدالة `send-push` بتحوّلها لإشعار Push (FCM)
/// على باقي أجهزة المدير. بتشتغل على كل المنصات (ومنها ويندوز) لأنها طلب HTTP عادي من غير Firebase.
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// توكن الجهاز ده (بيتكتب من push_firebase.dart)، علشان السيرفر ما يبعتش للجهاز اللي عمل الحدث.
const pushTokenPrefKey = 'khalifa_push_token';

class AlertEvent {
  const AlertEvent(this.title, this.body, this.tag);
  final String title, body, tag;
  Map<String, String> toJson() => {'title': title, 'body': body, 'tag': tag};
}

typedef AlertSender = Future<bool> Function(List<AlertEvent> events);

/// true لو الطلب نجح. أي فشل (نت، جلسة منتهية، السيرفر مش متظبط) بيرجّع false من غير ما التطبيق يتأثر.
Future<bool> sendShopAlerts(List<AlertEvent> events) async {
  if (events.isEmpty) return true;
  try {
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) return false;
    final prefs = await SharedPreferences.getInstance();
    await client.functions.invoke('send-push', body: {
      'events': [for (final e in events.take(10)) e.toJson()],
      'exclude_token': prefs.getString(pushTokenPrefKey),
    });
    return true;
  } catch (_) {
    return false;
  }
}
