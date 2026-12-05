/// تسجيل الجهاز لاستقبال Push. الويب من غير Firebase، وويندوز بيتبدّل بالنسخة الفاضية في الـ CI.
export 'push_noop.dart' if (dart.library.io) 'push_firebase.dart';
