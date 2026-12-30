package com.example.once_simple_azar

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private lateinit var keystoreManager: KeystoreBiometricManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        keystoreManager = KeystoreBiometricManager(this)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.example.once_simple_azar/keystore",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(keystoreManager.isBiometricAvailable())
                "setup" -> {
                    val plainText = call.argument<String>("plainText")
                    val expectedHash = call.argument<String>("expectedHash")
                    if (plainText == null || expectedHash == null) {
                        result.error("INVALID_ARGUMENT", "Faltan argumentos", null)
                    } else {
                        keystoreManager.setup(
                            plainTextBase64 = plainText,
                            expectedHashBase64 = expectedHash,
                            onSuccess = { result.success(it) },
                            onError = { code, message -> result.error(code, message, null) },
                        )
                    }
                }
                "unlock" -> {
                    val ciphertext = call.argument<String>("ciphertext")
                    val iv = call.argument<String>("iv")
                    val hash = call.argument<String>("hash")
                    if (ciphertext == null || iv == null || hash == null) {
                        result.error("INVALID_ARGUMENT", "Faltan argumentos", null)
                    } else {
                        keystoreManager.unlock(
                            ciphertextBase64 = ciphertext,
                            ivBase64 = iv,
                            expectedHashBase64 = hash,
                            onSuccess = { result.success(it) },
                            onError = { code, message -> result.error(code, message, null) },
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (::keystoreManager.isInitialized) {
            keystoreManager.cancel()
        }
        super.onDestroy()
    }
}
