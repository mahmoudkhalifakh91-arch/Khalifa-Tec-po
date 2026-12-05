import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'core/login_email.dart';
import 'core/models.dart';
import 'core/pos_data.dart' show PosException;

const _profileKey = 'khalifa_auth_profile_v1';

/// تسجيل الدخول عن طريق Supabase Auth.
/// الجلسة بتتحفظ على الجهاز، وبيانات المستخدم (الاسم والصلاحية) بتتخزن نسخة منها
/// علشان التطبيق يفتح من غير نت. مصدر الصلاحيات الحقيقي هو السيرفر (RLS)،
/// والنسخة المحلية للعرض بس.
class AuthService {
  AuthService._(this._prefs);
  final SharedPreferences _prefs;

  /// true بعد التأكد من كود الاسترجاع، فتظهر شاشة كلمة المرور الجديدة.
  final recovering = ValueNotifier<bool>(false);

  static Future<AuthService> init() async {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabasePublishableKey);
    return AuthService._(await SharedPreferences.getInstance());
  }

  /// إرسال كود استرجاع كلمة المرور (للحسابات اللي بإيميل حقيقي بس).
  Future<void> sendResetCode(String identifier) async {
    final email = identifier.trim();
    if (!email.contains('@') || email.toLowerCase().endsWith('@$employeeEmailDomain')) {
      throw PosException('اكتب إيميلك الأول. لو بتدخل باسم مستخدم، كلم المدير');
    }
    try {
      await _client.auth.resetPasswordForEmail(email);
    } on AuthException catch (e) {
      throw PosException('تعذّر إرسال الكود: ${e.message}');
    } catch (_) {
      throw PosException('تعذّر الاتصال بالإنترنت');
    }
  }

  Future<void> verifyResetCode(String identifier, String code) async {
    try {
      await _client.auth.verifyOTP(
        email: identifier.trim(),
        token: code.trim(),
        type: OtpType.recovery,
      );
    } on AuthException {
      throw PosException('الكود غلط أو انتهت صلاحيته');
    } catch (_) {
      throw PosException('تعذّر الاتصال بالإنترنت');
    }
  }

  Future<void> updatePassword(String password) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: password));
    } on AuthException catch (e) {
      throw PosException('تعذّر تغيير كلمة المرور: ${e.message}');
    } catch (_) {
      throw PosException('تعذّر الاتصال بالإنترنت');
    }
  }

  SupabaseClient get _client => Supabase.instance.client;

  /// معرّف المستخدم الحالي على السيرفر.
  String? get currentUid => _client.auth.currentUser?.id;

  /// مستخدمين المحل (الـ RLS بيرجّع محلك بس).
  Future<List<Map<String, dynamic>>> listUsers() async {
    try {
      return await _client.from('profiles').select('id, username, role, active').order('username');
    } catch (_) {
      throw PosException('تعذّر تحميل المستخدمين، راجع النت');
    }
  }

  /// إضافة / تغيير كلمة مرور / إيقاف، عن طريق دالة manage-users على السيرفر.
  Future<void> manageUser(Map<String, dynamic> body) async {
    try {
      await _client.functions.invoke('manage-users', body: body);
    } on FunctionException catch (e) {
      final d = e.details;
      throw PosException(d is Map && d['error'] != null ? '${d['error']}' : 'تعذّر تنفيذ العملية (${e.status})');
    } catch (_) {
      throw PosException('تعذّر الاتصال بالإنترنت');
    }
  }

  AppUser _toUser(Map<String, dynamic> p) => AppUser(
        id: 0,
        username: p['username'] as String,
        role: p['role'] == 'manager' ? roleManager : roleEmployee,
        salt: '',
        hash: '',
      );

  /// المستخدم المحفوظ من آخر دخول (من غير اتصال). null = لازم يسجل دخول.
  AppUser? restoreUser() {
    final session = _client.auth.currentSession;
    final raw = _prefs.getString(_profileKey);
    if (session == null || raw == null) return null;
    try {
      final p = jsonDecode(raw) as Map<String, dynamic>;
      if (p['uid'] != session.user.id) return null;
      return _toUser(p);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _fetchProfile(String uid) =>
      _client.from('profiles').select('username, role, active').eq('id', uid).single();

  /// تسجيل دخول. بيرمي PosException برسالة عربي مفهومة.
  Future<AppUser> signIn(String identifier, String password) async {
    if (identifier.trim().isEmpty || password.isEmpty) {
      throw PosException('ادخل اسم المستخدم وكلمة المرور');
    }
    try {
      final res = await _client.auth.signInWithPassword(
        email: loginEmail(identifier),
        password: password,
      );
      final uid = res.user?.id;
      if (uid == null) throw PosException('تعذّر تسجيل الدخول');
      final p = await _fetchProfile(uid);
      if (p['active'] != true) {
        await signOut();
        throw PosException('الحساب ده موقوف، كلم المدير');
      }
      await _prefs.setString(_profileKey, jsonEncode({...p, 'uid': uid}));
      return _toUser(p);
    } on PosException {
      rethrow;
    } on AuthException catch (e) {
      final bad = e.statusCode == '400' || e.message.toLowerCase().contains('invalid');
      throw PosException(bad ? 'بيانات الدخول غير صحيحة' : 'تعذّر تسجيل الدخول: ${e.message}');
    } on PostgrestException {
      await signOut();
      throw PosException('الحساب مش مربوط بمحل، كلم المدير');
    } catch (_) {
      throw PosException('تعذّر الاتصال بالإنترنت. أول تسجيل دخول على الجهاز يحتاج نت');
    }
  }

  /// مراجعة الحساب مع السيرفر (لو فيه نت). null = مفيش تغيير أو مفيش اتصال.
  /// بيرجّع [revoked] = true لو الحساب اتوقف أو اتشال.
  Future<({AppUser? user, bool revoked})> verify() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return (user: null, revoked: true);
    try {
      final p = await _fetchProfile(uid);
      if (p['active'] != true) return (user: null, revoked: true);
      await _prefs.setString(_profileKey, jsonEncode({...p, 'uid': uid}));
      return (user: _toUser(p), revoked: false);
    } on PostgrestException catch (e) {
      // مفيش صف للمستخدم = اتشال من المحل
      if (e.code == 'PGRST116') return (user: null, revoked: true);
      return (user: null, revoked: false);
    } catch (_) {
      return (user: null, revoked: false); // مفيش نت: كمّل بالنسخة المحفوظة
    }
  }

  Future<void> signOut() async {
    await _prefs.remove(_profileKey);
    try {
      await _client.auth.signOut();
    } catch (_) {
      // مفيش نت: الجلسة المحلية اتمسحت، والسيرفر هيلغيها لما تنتهي.
    }
  }
}
