package com.exattapdv.pesagem_totem

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Impressora USB (classe de impressora, ex.: Fly 5890C / POS58) ligada
 * por cabo OTG: lista as impressoras conectadas e envia bytes crus
 * (ESC/POS já prontos no Dart) por bulk transfer — ver
 * `AndroidUsbPrinter` no lado Dart.
 *
 * O endereço de uma impressora é "vendorId:productId", estável entre
 * reconexões (o caminho /dev/bus/usb muda a cada vez que o cabo é
 * ligado).
 */
class UsbPrinterChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "pesagem_totem/usb_printer"
        private const val ACTION_USB_PERMISSION = "com.exattapdv.pesagem_totem.USB_PRINTER_PERMISSION"
        private const val TRANSFER_TIMEOUT_MS = 5000
        private const val CHUNK_SIZE = 4096
    }

    private val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "list" -> result.success(listPrinters())
            "print" -> {
                val address = call.argument<String>("address")
                val bytes = call.argument<ByteArray>("bytes")
                if (address == null || bytes == null) {
                    result.error("ARGS", "Endereço ou dados ausentes.", null)
                    return
                }
                print(address, bytes, result)
            }
            else -> result.notImplemented()
        }
    }

    private fun address(device: UsbDevice) = "${device.vendorId}:${device.productId}"

    private fun printerInterface(device: UsbDevice): UsbInterface? {
        for (i in 0 until device.interfaceCount) {
            val intf = device.getInterface(i)
            if (intf.interfaceClass == UsbConstants.USB_CLASS_PRINTER && bulkOut(intf) != null) {
                return intf
            }
        }
        return null
    }

    private fun bulkOut(intf: UsbInterface): UsbEndpoint? {
        for (e in 0 until intf.endpointCount) {
            val endpoint = intf.getEndpoint(e)
            if (endpoint.type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                endpoint.direction == UsbConstants.USB_DIR_OUT
            ) {
                return endpoint
            }
        }
        return null
    }

    private fun listPrinters(): List<Map<String, String>> =
        usbManager.deviceList.values
            .filter { printerInterface(it) != null }
            .map { device ->
                val name = listOfNotNull(device.manufacturerName, device.productName)
                    .joinToString(" ")
                    .ifBlank { "Impressora USB" }
                mapOf("name" to name, "address" to address(device))
            }

    private fun print(address: String, bytes: ByteArray, result: MethodChannel.Result) {
        val device = usbManager.deviceList.values.firstOrNull { address(it) == address }
        if (device == null) {
            result.error("NOT_FOUND", "Impressora USB não encontrada. Verifique o cabo OTG.", null)
            return
        }
        withPermission(device) { granted ->
            if (!granted) {
                result.error("PERMISSION", "Permissão para usar a impressora USB negada.", null)
                return@withPermission
            }
            Thread {
                val error = send(device, bytes)
                mainHandler.post {
                    if (error == null) result.success(true) else result.error("SEND", error, null)
                }
            }.start()
        }
    }

    /** Envia os bytes; devolve a mensagem de erro, ou null se deu certo. */
    private fun send(device: UsbDevice, bytes: ByteArray): String? {
        val intf = printerInterface(device) ?: return "A impressora USB não tem interface de impressão."
        val endpoint = bulkOut(intf) ?: return "A impressora USB não tem saída de dados."
        val connection = usbManager.openDevice(device) ?: return "Não foi possível abrir a impressora USB."
        try {
            if (!connection.claimInterface(intf, true)) {
                return "A impressora USB está em uso por outro aplicativo."
            }
            var offset = 0
            while (offset < bytes.size) {
                val length = minOf(CHUNK_SIZE, bytes.size - offset)
                val sent = connection.bulkTransfer(endpoint, bytes, offset, length, TRANSFER_TIMEOUT_MS)
                if (sent <= 0) {
                    return "A impressora não respondeu — verifique se está ligada e com papel."
                }
                offset += sent
            }
            connection.releaseInterface(intf)
            return null
        } finally {
            connection.close()
        }
    }

    private fun withPermission(device: UsbDevice, onResult: (Boolean) -> Unit) {
        if (usbManager.hasPermission(device)) {
            onResult(true)
            return
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                if (intent.action != ACTION_USB_PERMISSION) return
                context.unregisterReceiver(this)
                onResult(intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false))
            }
        }
        val filter = IntentFilter(ACTION_USB_PERMISSION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(receiver, filter)
        }
        // A intenção precisa ser mutável (o sistema acrescenta o
        // resultado) e explícita para o próprio app (Android 14+).
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val intent = Intent(ACTION_USB_PERMISSION).setPackage(context.packageName)
        usbManager.requestPermission(device, PendingIntent.getBroadcast(context, 0, intent, flags))
    }
}
