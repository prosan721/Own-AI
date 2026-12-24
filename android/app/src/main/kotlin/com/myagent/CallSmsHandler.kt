package com.myagent

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.CallLog
import android.provider.Telephony
import android.telecom.TelecomManager
import android.telephony.SmsManager

/**
 * Handles direct SMS read/send, direct calls, call logs, and answer/end call
 * via TelecomManager where Android permits.
 *
 * Security rule: Every SMS body is checked by [BankingBlocker.containsSensitiveText]
 * before leaving Kotlin. Matching OTP/PIN/CVV/MPIN/IFSC content is dropped
 * immediately and never returned, logged, or spoken.
 */
object CallSmsHandler {

    private fun hasPermission(context: Context, permission: String): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    fun getSmsMessages(
        context: Context,
        sender: String?,
        query: String?,
        startMillis: Long?,
        endMillis: Long?,
        limit: Int = 25,
    ): List<Map<String, Any?>> {
        if (!hasPermission(context, Manifest.permission.READ_SMS)) {
            return emptyList()
        }

        val selections = mutableListOf<String>()
        val args = mutableListOf<String>()

        if (!sender.isNullOrBlank()) {
            selections.add("${Telephony.Sms.ADDRESS} LIKE ?")
            args.add("%${sender.trim()}%")
        }
        if (startMillis != null && startMillis > 0L) {
            selections.add("${Telephony.Sms.DATE} >= ?")
            args.add(startMillis.toString())
        }
        if (endMillis != null && endMillis > 0L) {
            selections.add("${Telephony.Sms.DATE} <= ?")
            args.add(endMillis.toString())
        }

        val selectionStr = if (selections.isEmpty()) null else selections.joinToString(" AND ")
        val selectionArgs = if (args.isEmpty()) null else args.toTypedArray()
        val maxItems = limit.coerceIn(1, 100)
        val results = mutableListOf<Map<String, Any?>>()

        val cursor = try {
            context.contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(
                    Telephony.Sms._ID,
                    Telephony.Sms.ADDRESS,
                    Telephony.Sms.BODY,
                    Telephony.Sms.DATE,
                    Telephony.Sms.TYPE,
                ),
                selectionStr,
                selectionArgs,
                "${Telephony.Sms.DATE} DESC",
            )
        } catch (_: SecurityException) {
            return emptyList()
        }

        cursor?.use { c ->
            val idIdx = c.getColumnIndex(Telephony.Sms._ID)
            val addrIdx = c.getColumnIndex(Telephony.Sms.ADDRESS)
            val bodyIdx = c.getColumnIndex(Telephony.Sms.BODY)
            val dateIdx = c.getColumnIndex(Telephony.Sms.DATE)
            val typeIdx = c.getColumnIndex(Telephony.Sms.TYPE)

            val needle = query?.trim()?.lowercase()
            while (c.moveToNext() && results.size < maxItems) {
                val rawBody = if (bodyIdx >= 0) c.getString(bodyIdx).orEmpty() else ""
                // Immediately drop any OTP / PIN / CVV / MPIN / IFSC message.
                if (BankingBlocker.containsSensitiveText(rawBody).sensitive) {
                    continue
                }
                if (!needle.isNullOrEmpty() && !rawBody.lowercase().contains(needle)) {
                    continue
                }
                val address = if (addrIdx >= 0) c.getString(addrIdx).orEmpty() else ""
                val id = if (idIdx >= 0) c.getString(idIdx).orEmpty() else ""
                val dateMs = if (dateIdx >= 0) c.getLong(dateIdx) else 0L
                val type = if (typeIdx >= 0) c.getInt(typeIdx) else 0

                results.add(
                    mapOf(
                        "id" to id,
                        "address" to address,
                        "body" to rawBody,
                        "dateMillis" to dateMs,
                        "type" to type,
                    )
                )
            }
        }
        return results
    }

    fun sendSms(context: Context, address: String, body: String): Map<String, Any?> {
        if (!hasPermission(context, Manifest.permission.SEND_SMS)) {
            return mapOf("sent" to false, "reason" to "PERMISSION_DENIED_SEND_SMS")
        }
        val cleanAddress = address.trim()
        val cleanBody = body.trim()
        if (cleanAddress.isEmpty() || cleanBody.isEmpty()) {
            return mapOf("sent" to false, "reason" to "INVALID_ARGS")
        }
        if (BankingBlocker.containsSensitiveText(cleanBody).sensitive) {
            return mapOf("sent" to false, "reason" to "BLOCKED_SENSITIVE_CONTENT")
        }

        return try {
            val smsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                context.getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            }
            if (smsManager == null) {
                return mapOf("sent" to false, "reason" to "SMS_MANAGER_UNAVAILABLE")
            }
            val parts = smsManager.divideMessage(cleanBody)
            if (parts.size > 1) {
                smsManager.sendMultipartTextMessage(cleanAddress, null, parts, null, null)
            } else {
                smsManager.sendTextMessage(cleanAddress, null, cleanBody, null, null)
            }
            mapOf("sent" to true, "reason" to null)
        } catch (e: Exception) {
            mapOf("sent" to false, "reason" to (e.message ?: "SEND_FAILED"))
        }
    }

    fun placeCall(context: Context, phoneNumber: String): Map<String, Any?> {
        val cleanNumber = phoneNumber.trim()
        if (cleanNumber.isEmpty()) {
            return mapOf("placed" to false, "reason" to "INVALID_NUMBER")
        }

        if (!hasPermission(context, Manifest.permission.CALL_PHONE)) {
            // Graceful fallback to dialer if CALL_PHONE isn't granted yet.
            return try {
                val dialIntent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:${Uri.encode(cleanNumber)}")).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(dialIntent)
                mapOf("placed" to false, "reason" to "PERMISSION_DENIED_OPENED_DIALER")
            } catch (e: Exception) {
                mapOf("placed" to false, "reason" to (e.message ?: "PERMISSION_DENIED_CALL_PHONE"))
            }
        }

        return try {
            val callIntent = Intent(Intent.ACTION_CALL, Uri.parse("tel:${Uri.encode(cleanNumber)}")).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(callIntent)
            mapOf("placed" to true, "reason" to null)
        } catch (e: Exception) {
            mapOf("placed" to false, "reason" to (e.message ?: "CALL_FAILED"))
        }
    }

    fun getCallLogs(
        context: Context,
        missedOnly: Boolean = false,
        startMillis: Long? = null,
        endMillis: Long? = null,
        limit: Int = 25,
    ): List<Map<String, Any?>> {
        if (!hasPermission(context, Manifest.permission.READ_CALL_LOG)) {
            return emptyList()
        }

        val selections = mutableListOf<String>()
        val args = mutableListOf<String>()

        if (missedOnly) {
            selections.add("${CallLog.Calls.TYPE} = ?")
            args.add(CallLog.Calls.MISSED_TYPE.toString())
        }
        if (startMillis != null && startMillis > 0L) {
            selections.add("${CallLog.Calls.DATE} >= ?")
            args.add(startMillis.toString())
        }
        if (endMillis != null && endMillis > 0L) {
            selections.add("${CallLog.Calls.DATE} <= ?")
            args.add(endMillis.toString())
        }

        val selectionStr = if (selections.isEmpty()) null else selections.joinToString(" AND ")
        val selectionArgs = if (args.isEmpty()) null else args.toTypedArray()
        val maxItems = limit.coerceIn(1, 100)
        val results = mutableListOf<Map<String, Any?>>()

        val cursor = try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(
                    CallLog.Calls.NUMBER,
                    CallLog.Calls.CACHED_NAME,
                    CallLog.Calls.TYPE,
                    CallLog.Calls.DATE,
                    CallLog.Calls.DURATION,
                ),
                selectionStr,
                selectionArgs,
                "${CallLog.Calls.DATE} DESC",
            )
        } catch (_: SecurityException) {
            return emptyList()
        }

        cursor?.use { c ->
            val numIdx = c.getColumnIndex(CallLog.Calls.NUMBER)
            val nameIdx = c.getColumnIndex(CallLog.Calls.CACHED_NAME)
            val typeIdx = c.getColumnIndex(CallLog.Calls.TYPE)
            val dateIdx = c.getColumnIndex(CallLog.Calls.DATE)
            val durIdx = c.getColumnIndex(CallLog.Calls.DURATION)

            while (c.moveToNext() && results.size < maxItems) {
                val rawType = if (typeIdx >= 0) c.getInt(typeIdx) else 0
                val typeLabel = when (rawType) {
                    CallLog.Calls.INCOMING_TYPE -> "incoming"
                    CallLog.Calls.OUTGOING_TYPE -> "outgoing"
                    CallLog.Calls.MISSED_TYPE -> "missed"
                    CallLog.Calls.REJECTED_TYPE -> "rejected"
                    else -> "other"
                }
                results.add(
                    mapOf(
                        "number" to (if (numIdx >= 0) c.getString(numIdx).orEmpty() else ""),
                        "name" to (if (nameIdx >= 0) c.getString(nameIdx).orEmpty() else ""),
                        "type" to typeLabel,
                        "dateMillis" to (if (dateIdx >= 0) c.getLong(dateIdx) else 0L),
                        "durationSec" to (if (durIdx >= 0) c.getLong(durIdx) else 0L),
                    )
                )
            }
        }
        return results
    }

    fun answerCall(context: Context): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return mapOf("ok" to false, "reason" to "REQUIRES_ANDROID_8_OR_HIGHER")
        }
        if (!hasPermission(context, Manifest.permission.ANSWER_PHONE_CALLS)) {
            return mapOf("ok" to false, "reason" to "PERMISSION_DENIED_ANSWER_PHONE_CALLS")
        }
        return try {
            val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                ?: return mapOf("ok" to false, "reason" to "TELECOM_UNAVAILABLE")
            @Suppress("DEPRECATION")
            telecom.acceptRingingCall()
            mapOf("ok" to true, "reason" to null)
        } catch (e: Exception) {
            mapOf("ok" to false, "reason" to (e.message ?: "ANSWER_FAILED"))
        }
    }

    fun endCall(context: Context): Map<String, Any?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return mapOf("ok" to false, "reason" to "REQUIRES_ANDROID_9_OR_HIGHER")
        }
        if (!hasPermission(context, Manifest.permission.ANSWER_PHONE_CALLS)) {
            return mapOf("ok" to false, "reason" to "PERMISSION_DENIED_ANSWER_PHONE_CALLS")
        }
        return try {
            val telecom = context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                ?: return mapOf("ok" to false, "reason" to "TELECOM_UNAVAILABLE")
            @Suppress("DEPRECATION")
            val ended = telecom.endCall()
            mapOf("ok" to ended, "reason" to if (ended) null else "NO_ACTIVE_CALL_OR_RESTRICTED")
        } catch (e: Exception) {
            mapOf("ok" to false, "reason" to (e.message ?: "END_CALL_FAILED"))
        }
    }
}
