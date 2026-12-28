"""Adds what the generated Android project needs: permissions, the home
widget, biometric-capable activity and core library desugaring."""
import pathlib, re, shutil

root = pathlib.Path('android/app')
manifest = root / 'src/main/AndroidManifest.xml'
m = manifest.read_text()
perms = (
    '<uses-permission android:name="android.permission.INTERNET"/>\n'
    '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>\n'
    '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>\n'
    '    <uses-permission android:name="android.permission.USE_BIOMETRIC"/>\n'
    '    <queries><intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>\n'
    '    <application android:usesCleartextTraffic="true"'
)
m = m.replace('<application', perms, 1)
m = m.replace('android:label="router_control"', 'android:label="Router Core"')
receiver = '''        <receiver android:name=".RouterWidgetProvider" android:exported="true">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/router_widget_info" />
        </receiver>
    </application>'''
m = m.replace('    </application>', receiver, 1)
manifest.write_text(m)

# resources and widget provider
for sub in ['layout', 'xml', 'drawable']:
    for f in pathlib.Path('platform/android/res', sub).glob('*'):
        dst = root / 'src/main/res' / sub
        dst.mkdir(parents=True, exist_ok=True)
        shutil.copy(f, dst / f.name)

kt_dir = next((root / 'src/main/kotlin').rglob('MainActivity.kt')).parent
shutil.copy('platform/android/kotlin/RouterWidgetProvider.kt', kt_dir / 'RouterWidgetProvider.kt')

# local_auth needs a FragmentActivity
main = kt_dir / 'MainActivity.kt'
t = main.read_text()
t = t.replace('io.flutter.embedding.android.FlutterActivity', 'io.flutter.embedding.android.FlutterFragmentActivity')
t = re.sub(r':\s*FlutterActivity\(\)', ': FlutterFragmentActivity()', t)
main.write_text(t)

# flutter_local_notifications needs core library desugaring
g = root / 'build.gradle.kts'
k = g.read_text()
if 'isCoreLibraryDesugaringEnabled' not in k:
    k = k.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
    if re.search(r'^dependencies\s*\{', k, re.M):
        k = re.sub(r'^dependencies\s*\{', 'dependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")', k, count=1, flags=re.M)
    else:
        k += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
g.write_text(k)

print(manifest.read_text())
print(main.read_text())
print(k)
