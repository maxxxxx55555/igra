"""Exercise the release template and bundle checks without signing credentials."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from zipfile import ZipFile

from tools.release import OwnerReleaseConsole as console
from tools.release import prepare_rewarded_android as android


class AndroidReleaseTests(TestCase):
    def test_template(self):
        with TemporaryDirectory() as directory:
            source = Path(directory) / "source.zip"
            output = Path(directory) / "output.zip"
            with ZipFile(source, "w") as files:
                files.writestr(android.GRADLE, "android {}")
                files.writestr(android.MANIFEST, "<manifest>\n    <application>\n    </application>\n</manifest>")
                files.writestr("gradle.properties", "org.gradle.daemon = true\norg.gradle.jvmargs=-Xmx4g -Dfoo=bar")
                files.writestr("gradlew", 'org.gradle.wrapper.GradleWrapperMain \\\n    "$@"')
                files.writestr("gradlew.bat", 'java -jar "%APP_HOME%\\gradle\\wrapper\\gradle-wrapper.jar" %*\r\n')
            android.prepare(source, output)
            with ZipFile(output) as files:
                self.assertEqual(files.read("gradle.properties").splitlines(),
                                 [b"org.gradle.jvmargs=-Xmx2048m -Dfoo=bar", b"org.gradle.daemon=false"])
                for name in ("gradlew", "gradlew.bat"):
                    self.assertEqual(files.read(name).count(b"--no-daemon"), 1)
                self.assertIn(android.config()["android_app_id"].encode(), files.read(android.MANIFEST))
                self.assertNotIn(b"billingclient:", files.read("rewarded-dependencies.gradle"))
                self.assertIn(b"billingclient:billing:8.3.0", files.read("billing-dependencies.gradle"))

    def test_missing_properties(self):
        self.assertEqual(android.release_properties(""), "org.gradle.jvmargs=-Xmx2048m\norg.gradle.daemon=false\n")

    def test_manifest(self):
        xml = """<manifest xmlns:android="http://schemas.android.com/apk/res/android"
          package="com.maxsimkasky.laststreetlight" android:versionCode="21">
          <uses-sdk android:minSdkVersion="29" android:targetSdkVersion="36"/>
          <uses-permission android:name="android.permission.INTERNET"/>
          <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
          <uses-permission android:name="android.permission.VIBRATE"/>
          <uses-permission android:name="com.android.vending.BILLING"/>
          <application>
            <meta-data android:name="com.google.android.play.billingclient.version" android:value="8.3.0"/>
            <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="expected"/>
          </application>
        </manifest>"""
        console.verify_manifest(xml, 21, "expected")
        for old, new in (("36", "35"), ("29", "30"), ("21", "22"), ("8.3.0", "8.2.0"),
                         ("VIBRATE", "CAMERA"), ("expected", "stale")):
            with self.subTest(old=old), self.assertRaises(ValueError):
                console.verify_manifest(xml.replace(old, new), 21, "expected")
