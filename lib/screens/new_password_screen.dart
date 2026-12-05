import 'package:flutter/material.dart';

import '../core/pos_data.dart' show PosException;
import '../store.dart';
import '../widgets.dart';

/// بتظهر بعد التأكد من كود استرجاع كلمة المرور.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key, required this.store});
  final PosStore store;
  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// خروج من جلسة الاسترجاع والرجوع لشاشة الدخول.
  void _close() {
    widget.store.logout();
    widget.store.auth!.recovering.value = false;
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_pass.text.length < 6) {
      toast(context, 'كلمة المرور لازم 6 حروف على الأقل', error: true);
      return;
    }
    if (_pass.text != _confirm.text) {
      toast(context, 'كلمتين المرور مش زي بعض', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.store.auth!.updatePassword(_pass.text);
      if (!mounted) return;
      toast(context, 'تم تغيير كلمة المرور، سجل دخول بيها');
      _close();
    } on PosException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('كلمة مرور جديدة', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    field(_pass, 'كلمة المرور الجديدة', password: true),
                    field(_confirm, 'تأكيد كلمة المرور', password: true, onSubmitted: (_) => _save()),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy ? null : _save,
                      child: const Text('حفظ'),
                    ),
                    TextButton(onPressed: _busy ? null : _close, child: const Text('إلغاء')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
