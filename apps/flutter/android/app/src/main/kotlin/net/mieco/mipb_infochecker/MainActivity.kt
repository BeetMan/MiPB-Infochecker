package net.mieco.mipb_infochecker

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Android 上 hidapi 不可用，USB HID 读写走自己的 UsbManager 插件
        flutterEngine.plugins.add(MipbUsbPlugin())
    }
}
