package com.example.once_simple_azar

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.security.InvalidKeyException
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class KeystoreBiometricManager(private val activity: FragmentActivity) {
    companion object {
        private const val KEY_ALIAS = "once_simple_azar_unlock_v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
    }

    private var biometricPrompt: BiometricPrompt? = null
    private var authenticationInProgress = false

    fun isBiometricAvailable(): Boolean {
        return try {
            BiometricManager.from(activity).canAuthenticate(
                BiometricManager.Authenticators.BIOMETRIC_STRONG
            ) == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    fun setup(
        plainTextBase64: String,
        expectedHashBase64: String,
        onSuccess: (Map<String, String>) -> Unit,
        onError: (String, String?) -> Unit,
    ) {
        if (!beginAuthentication(onError)) return
        if (!isBiometricAvailable()) {
            finishError(onError, "BIOMETRIC_UNAVAILABLE", null)
            return
        }

        val plainText = try {
            Base64.decode(plainTextBase64, Base64.NO_WRAP)
        } catch (e: Exception) {
            finishError(onError, "INVALID_ARGUMENT", e.message)
            return
        }

        try {
            val expectedHash = Base64.decode(expectedHashBase64, Base64.NO_WRAP)
            val actualHash = MessageDigest.getInstance("SHA-256").digest(plainText)
            if (!MessageDigest.isEqual(actualHash, expectedHash)) {
                throw KeystoreException("INVALID_ARGUMENT", "El hash no coincide.")
            }
            val cipher = createEncryptionCipher()
            authenticateWithCipher(
                cipher = cipher,
                onSuccess = { authenticatedCipher ->
                    val response = try {
                        val iv = authenticatedCipher.iv
                            ?: throw IllegalStateException("IV no disponible")
                        val encrypted = authenticatedCipher.doFinal(plainText)
                        mapOf(
                            "ciphertext" to Base64.encodeToString(encrypted, Base64.NO_WRAP),
                            "iv" to Base64.encodeToString(iv, Base64.NO_WRAP),
                        )
                    } catch (e: Exception) {
                        finishError(onError, "CRYPTO_ERROR", e.message)
                        null
                    } finally {
                        plainText.fill(0.toByte())
                    }
                    if (response != null) {
                        finishSuccess()
                        onSuccess(response)
                    }
                },
                onError = { code, message ->
                    plainText.fill(0.toByte())
                    finishError(onError, code, message)
                },
            )
        } catch (e: KeystoreException) {
            plainText.fill(0.toByte())
            finishError(onError, e.code, e.message)
        } catch (e: Exception) {
            plainText.fill(0.toByte())
            finishError(onError, "CRYPTO_ERROR", e.message)
        }
    }

    fun unlock(
        ciphertextBase64: String,
        ivBase64: String,
        expectedHashBase64: String,
        onSuccess: (Boolean) -> Unit,
        onError: (String, String?) -> Unit,
    ) {
        if (!beginAuthentication(onError)) return
        if (!isBiometricAvailable()) {
            finishError(onError, "BIOMETRIC_UNAVAILABLE", null)
            return
        }

        try {
            val ciphertext = Base64.decode(ciphertextBase64, Base64.NO_WRAP)
            val iv = Base64.decode(ivBase64, Base64.NO_WRAP)
            val expectedHash = Base64.decode(expectedHashBase64, Base64.NO_WRAP)
            val cipher = createDecryptionCipher(iv)
            authenticateWithCipher(
                cipher = cipher,
                onSuccess = { authenticatedCipher ->
                    val matches = try {
                        val plainText = authenticatedCipher.doFinal(ciphertext)
                        try {
                            val actualHash = MessageDigest.getInstance("SHA-256").digest(plainText)
                            MessageDigest.isEqual(actualHash, expectedHash)
                        } finally {
                            plainText.fill(0.toByte())
                        }
                    } catch (e: Exception) {
                        finishError(onError, "CRYPTO_ERROR", e.message)
                        null
                    }
                    if (matches != null) {
                        finishSuccess()
                        onSuccess(matches)
                    }
                },
                onError = { code, message -> finishError(onError, code, message) },
            )
        } catch (e: KeystoreException) {
            finishError(onError, e.code, e.message)
        } catch (e: InvalidKeyException) {
            finishError(onError, "KEY_INVALIDATED", e.message)
        } catch (e: Exception) {
            finishError(onError, "CRYPTO_ERROR", e.message)
        }
    }

    fun cancel() {
        biometricPrompt?.cancelAuthentication()
        biometricPrompt = null
        authenticationInProgress = false
    }

    private fun beginAuthentication(onError: (String, String?) -> Unit): Boolean {
        if (authenticationInProgress) {
            onError("AUTH_IN_PROGRESS", null)
            return false
        }
        authenticationInProgress = true
        return true
    }

    private fun finishSuccess() {
        authenticationInProgress = false
        biometricPrompt = null
    }

    private fun finishError(
        onError: (String, String?) -> Unit,
        code: String,
        message: String?,
    ) {
        authenticationInProgress = false
        biometricPrompt = null
        onError(code, message)
    }

    private fun authenticateWithCipher(
        cipher: Cipher,
        onSuccess: (Cipher) -> Unit,
        onError: (String, String?) -> Unit,
    ) {
        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Cupón ONCE")
            .setSubtitle("Verifica tu huella para continuar")
            .setNegativeButtonText("Usar PIN")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()

        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                val authenticatedCipher = result.cryptoObject?.cipher
                if (authenticatedCipher == null) {
                    onError("CRYPTO_ERROR", "CryptoObject no disponible")
                } else {
                    onSuccess(authenticatedCipher)
                }
            }

            override fun onAuthenticationFailed() {
                // El sistema mantiene el diálogo abierto para otro intento.
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                onError(mapBiometricError(errorCode), errString.toString())
            }
        }

        biometricPrompt = BiometricPrompt(
            activity,
            ContextCompat.getMainExecutor(activity),
            callback,
        )
        biometricPrompt?.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
    }

    private fun mapBiometricError(errorCode: Int): String {
        return when (errorCode) {
            BiometricPrompt.ERROR_NEGATIVE_BUTTON,
            BiometricPrompt.ERROR_USER_CANCELED,
            BiometricPrompt.ERROR_CANCELED,
            BiometricPrompt.ERROR_TIMEOUT,
            -> "AUTH_CANCELED"

            BiometricPrompt.ERROR_LOCKOUT,
            BiometricPrompt.ERROR_LOCKOUT_PERMANENT,
            -> "BIOMETRIC_LOCKOUT"

            BiometricPrompt.ERROR_HW_NOT_PRESENT,
            BiometricPrompt.ERROR_NO_BIOMETRICS,
            -> "BIOMETRIC_UNAVAILABLE"

            else -> "AUTH_ERROR"
        }
    }

    private fun createEncryptionCipher(): Cipher {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        if (keyStore.containsAlias(KEY_ALIAS)) {
            val existingKey = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
            if (existingKey != null) {
                try {
                    val cipher = Cipher.getInstance(TRANSFORMATION)
                    cipher.init(Cipher.ENCRYPT_MODE, existingKey)
                    return cipher
                } catch (_: InvalidKeyException) {
                    // La clave ya no es válida; se generará una nueva abajo.
                }
            }
            keyStore.deleteEntry(KEY_ALIAS)
        }

        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        val builder = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setInvalidatedByBiometricEnrollment(true)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(
                0,
                KeyProperties.AUTH_BIOMETRIC_STRONG,
            )
        } else {
            builder.setUserAuthenticationRequired(true)
        }

        keyGenerator.init(builder.build())
        keyGenerator.generateKey()

        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getSecretKey())
        return cipher
    }

    private fun createDecryptionCipher(iv: ByteArray): Cipher {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(
            Cipher.DECRYPT_MODE,
            getSecretKey(),
            GCMParameterSpec(128, iv),
        )
        return cipher
    }

    private fun getSecretKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore")
        keyStore.load(null)
        return keyStore.getKey(KEY_ALIAS, null) as? SecretKey
            ?: throw KeystoreException("KEY_NOT_FOUND", "No existe la clave de Keystore.")
    }

    private class KeystoreException(val code: String, message: String?) : Exception(message)
}
