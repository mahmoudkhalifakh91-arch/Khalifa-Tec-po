/// إعدادات Firebase (تسجيل الدخول + المستخدمين). الاتنين دول معرّفات عامة وآمن يتحطوا في التطبيق،
/// والحماية الفعلية من قواعد Firestore (ملف firebase/firestore.rules).
/// خدهم من: Firebase Console > Project settings > General (Project ID و Web API Key).
const firebaseProjectId = 'PUT_PROJECT_ID_HERE';
const firebaseApiKey = 'PUT_WEB_API_KEY_HERE';

/// الدخول بإيميل (المدير) أو باسم مستخدم (الموظفين).
/// اسم المستخدم بيتحول لإيميل داخلي ثابت، والموظف مش بيشوفه ولا بيحتاج إيميل حقيقي.
const employeeEmailDomain = 'pos.khalifa.local';
