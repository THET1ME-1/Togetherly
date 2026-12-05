package com.togetherly.love.restore

import android.content.Context
import android.os.Build
import android.os.CancellationSignal
import android.util.Log
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CreateCredentialResponse
import androidx.credentials.CreateRestoreCredentialRequest
import androidx.credentials.CreateRestoreCredentialResponse
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetRestoreCredentialOption
import androidx.credentials.RestoreCredential
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.restorecredential.E2eeUnavailableException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Ключ восстановления входа через Credential Manager (Restore Credentials).
 *
 * Человек ничего не видит: создание, получение и стирание идут без окон.
 * Вызовы блокирующие — звать не с главного потока (мост берёт свой поток,
 * агент резервной копии и так работает в фоне). Без Flutter: агенту копии
 * движок недоступен.
 *
 * Ответ — [Outcome]: строка ответа или имя исключения для Bugsink. Любая
 * неудача значит «живём без ключа», обычный вход остаётся.
 */
object RestoreKeyClient {
    private const val TAG = "RestoreKey"

    // Имена классов R8 в релизе переименует, поэтому причина — строка типа
    // исключения (`CredentialException.type`), она в сборке не меняется. Своя
    // строка — только для «нет шифрования копии»: константа библиотеки закрыта.
    private const val E2EE_UNAVAILABLE = "e2ee_unavailable"
    private val pool = Executors.newCachedThreadPool()

    class Outcome(val value: String?, val error: String?) {
        companion object {
            fun ok(value: String?) = Outcome(value, null)
            fun fail(error: String) = Outcome(null, error)
        }
    }

    /** Ключи восстановления есть с Android 9. */
    fun supported(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P

    /**
     * Создать ключ по параметрам сервера. Сначала с копией в облако, а если
     * сквозное шифрование копии недоступно (нет блокировки экрана) — только
     * для переноса «телефон в телефон».
     */
    fun create(ctx: Context, optionsJson: String, timeoutMs: Long = 20_000): Outcome {
        if (!supported()) return Outcome.fail("api_${Build.VERSION.SDK_INT}")
        val first = createOnce(ctx, optionsJson, cloud = true, timeoutMs)
        if (first.error != E2EE_UNAVAILABLE) return first
        Log.i(TAG, "облачная копия без шифрования недоступна, ключ только для переноса")
        return createOnce(ctx, optionsJson, cloud = false, timeoutMs)
    }

    private fun createOnce(ctx: Context, optionsJson: String, cloud: Boolean, timeoutMs: Long): Outcome {
        val request = try {
            CreateRestoreCredentialRequest(optionsJson, cloud)
        } catch (e: Exception) {
            return Outcome.fail("bad_options")
        }
        return await(timeoutMs) { signal, done ->
            CredentialManager.create(ctx).createCredentialAsync(ctx, request, signal, pool,
                object : CredentialManagerCallback<CreateCredentialResponse, CreateCredentialException> {
                    override fun onResult(result: CreateCredentialResponse) {
                        val json = (result as? CreateRestoreCredentialResponse)?.responseJson
                        done(if (json.isNullOrEmpty()) Outcome.fail("empty_response") else Outcome.ok(json))
                    }

                    override fun onError(e: CreateCredentialException) {
                        done(Outcome.fail(if (e is E2eeUnavailableException) E2EE_UNAVAILABLE else e.type))
                    }
                })
        }
    }

    /**
     * Войти ключом: подпись вызова сервера. Ключа нет, сервисов Google нет,
     * Android старше 9 или не уложились в [timeoutMs] — неудача, вход обычный.
     */
    fun get(ctx: Context, optionsJson: String, timeoutMs: Long = 4_000): Outcome {
        if (!supported()) return Outcome.fail("api_${Build.VERSION.SDK_INT}")
        val request = try {
            GetCredentialRequest.Builder().addCredentialOption(GetRestoreCredentialOption(optionsJson)).build()
        } catch (e: Exception) {
            return Outcome.fail("bad_options")
        }
        return await(timeoutMs) { signal, done ->
            CredentialManager.create(ctx).getCredentialAsync(ctx, request, signal, pool,
                object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                    override fun onResult(result: GetCredentialResponse) {
                        val json = (result.credential as? RestoreCredential)?.authenticationResponseJson
                        done(if (json.isNullOrEmpty()) Outcome.fail("not_restore_credential") else Outcome.ok(json))
                    }

                    override fun onError(e: GetCredentialException) {
                        done(Outcome.fail(e.type))
                    }
                })
        }
    }

    /** Стереть ключ на телефоне (выход из аккаунта, смена аккаунта) и отметку. */
    fun clear(ctx: Context, timeoutMs: Long = 10_000): Outcome {
        RestoreMarker.delete(ctx)
        if (!supported()) return Outcome.ok(null)
        val request = ClearCredentialStateRequest(ClearCredentialStateRequest.TYPE_CLEAR_RESTORE_CREDENTIAL)
        return await(timeoutMs) { signal, done ->
            CredentialManager.create(ctx).clearCredentialStateAsync(request, signal, pool,
                object : CredentialManagerCallback<Void?, ClearCredentialException> {
                    override fun onResult(result: Void?) = done(Outcome.ok(null))
                    override fun onError(e: ClearCredentialException) = done(Outcome.fail(e.type))
                })
        }
    }

    /** Ждёт ответа не дольше [timeoutMs]; не дождались — отменяем вызов. */
    private fun await(timeoutMs: Long, start: (CancellationSignal, (Outcome) -> Unit) -> Unit): Outcome {
        val latch = CountDownLatch(1)
        val signal = CancellationSignal()
        var outcome: Outcome = Outcome.fail("timeout")
        try {
            start(signal) { result ->
                outcome = result
                latch.countDown()
            }
        } catch (e: Exception) {
            // Без сервисов Google и на старых прошивках вызов бросает сразу.
            return Outcome.fail("start_failed")
        }
        if (!latch.await(timeoutMs, TimeUnit.MILLISECONDS)) {
            signal.cancel()
            return Outcome.fail("timeout")
        }
        if (outcome.error != null) Log.w(TAG, "ключ восстановления: ${outcome.error}")
        return outcome
    }
}
