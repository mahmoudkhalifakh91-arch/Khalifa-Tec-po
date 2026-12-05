"""بيظبط مشروع أندرويد (اللي بيعمله flutter create) علشان الإشعارات المجدولة."""
import pathlib

gradle = pathlib.Path('android/app/build.gradle.kts')
assert gradle.exists(), 'android/app/build.gradle.kts not found'
gradle.write_text(gradle.read_text() + """
android {
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
""")

manifest = pathlib.Path('android/app/src/main/AndroidManifest.xml')
xml = manifest.read_text()
xml = xml.replace('<application', '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application', 1)
pkg = 'com.dexterous.flutterlocalnotifications'
receivers = f"""    <receiver android:exported="false" android:name="{pkg}.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="{pkg}.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
    </application>"""
assert '</application>' in xml
manifest.write_text(xml.replace('</application>', receivers, 1))

# ---------- Firebase (إشعارات Push) ----------
import re

# مكتبات Firebase الجديدة محتاجة minSdk 24 على الأقل
gradle_text = gradle.read_text()
fixed = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = maxOf(flutter.minSdkVersion, 24)', gradle_text, count=1)
if fixed == gradle_text and 'maxOf(flutter.minSdkVersion, 24)' not in gradle_text:
    print('WARNING: minSdk line not found; set minSdk >= 24 manually if the build complains')
gradle.write_text(fixed)

# plugin بتاع google-services بيتفعّل بس لو ملف google-services.json موجود (من GitHub Secret)
if pathlib.Path('android/app/google-services.json').exists():
    settings = pathlib.Path('android/settings.gradle.kts')
    s = settings.read_text()
    s2 = re.sub(r'(id\("com\.android\.application"\)[^\n]*apply false)',
                r'\1\n    id("com.google.gms.google-services") version "4.4.2" apply false', s, count=1)
    assert s2 != s, 'could not add google-services plugin to android/settings.gradle.kts'
    settings.write_text(s2)
    g = gradle.read_text()
    g2 = g.replace('id("dev.flutter.flutter-gradle-plugin")', 'id("dev.flutter.flutter-gradle-plugin")\n    id("com.google.gms.google-services")', 1)
    assert g2 != g, 'could not add google-services plugin to android/app/build.gradle.kts'
    gradle.write_text(g2)
    print('Firebase: google-services plugin enabled')
else:
    print('Firebase: google-services.json not found, push notifications disabled in this build')
