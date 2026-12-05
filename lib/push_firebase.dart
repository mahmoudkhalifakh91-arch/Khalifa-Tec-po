import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'notify_stub.dart' as notify;
import 'remote_alerts.dart' show pushTokenPrefKey;

/// uid|token|وقت التسجيل. بنراجع السيرفر مرة في الأسبوع بس، وغير كده الفحص محلي ومجاني.
const _regKey = 'khalifa_push_reg_v1';
const _renewAfter = Duration(days: 7);
const _retryAfter = Duration(minutes: 5);

Future<void>? _running;
DateTime? _retryAt;
bool _listening = false;
String? _token;

/// [wanted] = true: سجّل الجهاز (لو المستخدم داخل والتنبيهات شغالة). false: الغي التسجيل.
/// بيتنادى كتير، وبيرجع فوراً من غير شبكة لو مفيش تغيير. أندرويد بس.
Future<void> syncPush(bool wanted) async {
  if (!Platform.isAndroid) return;
  while (_running != null) {
    await _running;
  }
  final retry = _retryAt;
  if (retry != null && DateTime.now().isBefore(retry)) return;
  final run = _apply(wanted);
  _running = run;
  try {
    await run;
    _retryAt = null;
  } catch (_) {
    _retryAt = DateTime.now().add(_retryAfter);
  } finally {
    _running = null;
  }
}

SupabaseClient get _client => Supabase.instance.client;

Future<void> _apply(bool wanted) async {
  final prefs = await SharedPreferences.getInstance();
  final uid = _client.auth.currentUser?.id;
  final reg = (prefs.getString(_regKey) ?? '').split('|');
  final hasReg = reg.length == 3;

  if (!wanted) {
    if (!hasReg) return;
    // لو مفيش جلسة مش هنقدر نلغيه من السيرفر، والتوكن بيتنقل لأي مستخدم يسجّل بعدنا على نفس الجهاز.
    if (uid != null && reg[0] == uid) {
      await _client.rpc('unregister_device', params: {'p_token': reg[1]});
    }
    await prefs.remove(_regKey);
    await prefs.remove(pushTokenPrefKey);
    return;
  }
  if (uid == null) return;

  await _ensureFirebase();
  final token = _token ?? await FirebaseMessaging.instance.getToken();
  if (token == null || token.isEmpty) throw StateError('no fcm token');
  _token = token;

  if (hasReg && reg[0] == uid && reg[1] == token) {
    final at = DateTime.fromMillisecondsSinceEpoch(int.tryParse(reg[2]) ?? 0);
    if (DateTime.now().difference(at) < _renewAfter) {
      await prefs.setString(pushTokenPrefKey, token);
      return;
    }
  }
  await _register(prefs, uid, token);
}

Future<void> _register(SharedPreferences prefs, String uid, String token) async {
  await _client.rpc('register_device', params: {'p_token': token, 'p_platform': 'android'});
  await prefs.setString(_regKey, '$uid|$token|${DateTime.now().millisecondsSinceEpoch}');
  await prefs.setString(pushTokenPrefKey, token);
}

Future<void> _ensureFirebase() async {
  if (_listening) return;
  await Firebase.initializeApp();
  await notify.notifyPermission(); // بيجهّز قناة الإشعارات قبل ما يوصل أي Push
  // التطبيق مفتوح: النظام مش بيعرض الـ Push لوحده، فبنعرضه إحنا. وهو مقفول أو في الخلفية النظام بيعرضه.
  FirebaseMessaging.onMessage.listen((msg) {
    final n = msg.notification;
    if (n == null) return;
    final tag = msg.data['tag'] ?? msg.messageId ?? 'push';
    unawaited(notify.notifyShow(n.title ?? '', n.body ?? '', '$tag'));
  });
  FirebaseMessaging.instance.onTokenRefresh.listen((t) {
    _token = t;
    unawaited(_onRefresh(t));
  });
  _listening = true;
}

Future<void> _onRefresh(String token) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final uid = _client.auth.currentUser?.id;
    if (uid == null || !prefs.containsKey(_regKey)) return; // مش مسجّل = مش عاوز Push
    await _register(prefs, uid, token);
  } catch (_) {
    // هيتسجّل في أول syncPush جاي
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_regKey);
  }
}
