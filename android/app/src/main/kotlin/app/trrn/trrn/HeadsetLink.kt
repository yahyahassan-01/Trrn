package app.trrn.trrn

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHeadset
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import java.lang.reflect.InvocationTargetException

/**
 * Hands a paired Bluetooth headset between the two phones.
 *
 * Android gives an app the audio-gateway side of HFP: it can ask a paired
 * headset to connect to this phone, or to drop the link. The Honor Choice X
 * holds one phone at a time, so a call on the SIM phone needs the carried
 * phone to let go first and then the SIM phone pulls the headset in.
 *
 * Nothing here needs root or Shizuku: connect/disconnect are ordinary
 * BluetoothHeadset calls, and on Android 12+ they need BLUETOOTH_CONNECT.
 */
class HeadsetLink(private val context: Context) {
    private var proxy: BluetoothHeadset? = null

    private val adapter: BluetoothAdapter?
        get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    /** Why the headset cannot be used here, or null when it can. */
    private fun problem(): String? {
        val bluetooth = adapter ?: return "no Bluetooth adapter"
        if (!bluetooth.isEnabled) return "Bluetooth is off"
        if (Build.VERSION.SDK_INT >= 31 &&
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
        ) {
            return "BLUETOOTH_CONNECT not granted"
        }
        return null
    }

    private fun device(name: String): BluetoothDevice? {
        val wanted = name.trim()
        if (wanted.isEmpty()) return null
        val bonded = try {
            adapter?.bondedDevices
        } catch (e: SecurityException) {
            null
        } ?: return null
        return bonded.firstOrNull { it.name?.contains(wanted, ignoreCase = true) == true }
    }

    /** The names of the phones' paired devices, for the log. */
    private fun bondedNames(): String {
        val names = try {
            adapter?.bondedDevices?.mapNotNull { it.name }
        } catch (e: SecurityException) {
            null
        } ?: return "unknown"
        return if (names.isEmpty()) "none" else names.joinToString(", ")
    }

    /** "connected to ...", "not connected (...)" or the reason it cannot be used. */
    fun state(name: String): String {
        problem()?.let { return it }
        val device = device(name) ?: return "no paired device matching \"$name\""
        val headset = proxy ?: return "headset profile not open yet (${device.name})"
        return try {
            when (headset.getConnectionState(device)) {
                BluetoothProfile.STATE_CONNECTED -> "connected to ${device.name}"
                BluetoothProfile.STATE_CONNECTING -> "connecting to ${device.name}"
                else -> "not connected (${device.name})"
            }
        } catch (e: SecurityException) {
            "no permission"
        }
    }

    fun connect(name: String, done: (Boolean, String) -> Unit) =
        withHeadset(name, done, "connect") { headset, device -> call(headset, "connect", device) }

    fun disconnect(name: String, done: (Boolean, String) -> Unit) =
        withHeadset(name, done, "disconnect") { headset, device -> call(headset, "disconnect", device) }

    /**
     * connect/disconnect on BluetoothHeadset are @SystemApi, so they are not in
     * the SDK the app compiles against. They are still ordinary public methods
     * at runtime, so they are called by reflection; if the phone blocks that,
     * the reply says so instead of pretending it worked.
     */
    private fun call(headset: BluetoothHeadset, method: String, device: BluetoothDevice): Boolean = try {
        val target = headset.javaClass.getMethod(method, BluetoothDevice::class.java)
        val result = try {
            target.invoke(headset, device)
        } catch (e: InvocationTargetException) {
            val cause = e.cause
            throw IllegalStateException(
                "$method was refused: ${cause?.message ?: cause ?: e}",
            )
        }
        result as? Boolean ?: false
    } catch (e: NoSuchMethodException) {
        throw IllegalStateException("this phone hides BluetoothHeadset.$method")
    }

    /** What the reflective call actually answered, for the log on the other phone. */
    private fun outcome(method: String, ok: Boolean, name: String): String = if (ok) {
        "$method returned true (asked $name)"
    } else {
        "$method returned false, the phone did not accept the request ($name)"
    }

    private fun withHeadset(
        name: String,
        done: (Boolean, String) -> Unit,
        method: String,
        action: (BluetoothHeadset, BluetoothDevice) -> Boolean,
    ) {
        problem()?.let { return done(false, it) }
        val device = device(name)
            ?: return done(
                false,
                "no paired device matching \"$name\" (paired: ${bondedNames()})",
            )
        val ready = proxy
        if (ready != null) {
            val ok = try {
                action(ready, device)
            } catch (e: Exception) {
                Log.w(TAG, "headset action refused: $e")
                return done(false, "${e.message ?: e}")
            }
            return done(ok, outcome(method, ok, device.name))
        }
        val bluetooth = adapter ?: return done(false, "no Bluetooth adapter")
        bluetooth.getProfileProxy(
            context,
            object : BluetoothProfile.ServiceListener {
                override fun onServiceConnected(profile: Int, service: BluetoothProfile) {
                    if (profile != BluetoothProfile.HEADSET) return
                    val headset = service as BluetoothHeadset
                    proxy = headset
                    val ok = try {
                        action(headset, device)
                    } catch (e: Exception) {
                        Log.w(TAG, "headset action refused: $e")
                        return done(false, "${e.message ?: e}")
                    }
                    done(ok, outcome(method, ok, device.name))
                }

                override fun onServiceDisconnected(profile: Int) {
                    proxy = null
                }
            },
            BluetoothProfile.HEADSET,
        )
    }

    companion object {
        private const val TAG = "TrrnBt"
    }
}
