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
