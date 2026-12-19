// its mAI life: calendars and task lists synced by DAVx5.
// SPDX-License-Identifier: GPL-3.0-only
//
// DAVx5 writes calendars into Android's calendar provider and task lists into
// OpenTasks or tasks.org (both use the OpenTasks contract). This reads them,
// and marks tasks done so DAVx5 syncs the change back to the server.
package life.itsmai.app

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.provider.CalendarContract
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

object DavBridge {
    const val CHANNEL = "itsmai/dav"
    private const val REQUEST_CODE = 4273
    private var pending: MethodChannel.Result? = null
    private val io = Executors.newSingleThreadExecutor()

    /// Task apps that implement the OpenTasks provider contract.
    private val taskProviders = mapOf(
        "opentasks" to Triple("org.dmfs.tasks", "org.dmfs.permission.READ_TASKS", "org.dmfs.permission.WRITE_TASKS"),
        "tasksorg" to Triple("org.tasks.opentasks", "org.tasks.permission.READ_TASKS", "org.tasks.permission.WRITE_TASKS"),
    )

    fun attach(activity: Activity, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(status(activity))
                "request" -> request(activity, call.argument<List<String>>("what").orEmpty(), result)
                "calendars" -> background(activity, result) { calendars(activity) }
                "events" -> background(activity, result) {
                    events(
                        activity,
                        call.argument<Number>("start")?.toLong() ?: 0L,
                        call.argument<Number>("end")?.toLong() ?: 0L,
                        call.argument<List<Number>>("calendars").orEmpty().map { it.toLong() },
                    )
                }
                "taskLists" -> background(activity, result) {
                    taskLists(activity, call.argument<String>("provider") ?: "")
                }
                "tasks" -> background(activity, result) {
                    tasks(
                        activity,
                        call.argument<String>("provider") ?: "",
                        call.argument<List<Number>>("lists").orEmpty().map { it.toLong() },
                        call.argument<Number>("doneSince")?.toLong() ?: 0L,
                    )
                }
                "setDone" -> background(activity, result) {
                    setDone(
                        activity,
                        call.argument<String>("provider") ?: "",
                        call.argument<Number>("id")?.toLong() ?: 0L,
                        call.argument<Boolean>("done") == true,
                    )
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun background(activity: Activity, result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            val value = try { work() } catch (e: Exception) { null }
            activity.runOnUiThread { result.success(value) }
        }
    }

    private fun granted(activity: Activity, permission: String) =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun installed(activity: Activity, authority: String) =
        activity.packageManager.resolveContentProvider(authority, 0) != null

    private fun status(activity: Activity): Map<String, Any?> = mapOf(
        "calendar" to granted(activity, Manifest.permission.READ_CALENDAR),
        "providers" to taskProviders.mapValues { (_, p) ->
            when {
                !installed(activity, p.first) -> "missing"
                granted(activity, p.second) && granted(activity, p.third) -> "granted"
                else -> "denied"
            }
        },
    )

    private fun request(activity: Activity, what: List<String>, result: MethodChannel.Result) {
        val wanted = what.flatMap { key ->
            when (key) {
                "calendar" -> listOf(Manifest.permission.READ_CALENDAR)
                else -> taskProviders[key]?.let { listOf(it.second, it.third) } ?: emptyList()
            }
        }.filter { !granted(activity, it) }
        if (wanted.isEmpty()) return result.success(true)
        pending?.success(false)
        pending = result
        try {
            activity.requestPermissions(wanted.toTypedArray(), REQUEST_CODE)
        } catch (e: Exception) {
            pending = null
            result.success(false)
        }
    }

    fun onPermissionResult(requestCode: Int, results: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending ?: return true
        pending = null
        result.success(results.isNotEmpty() && results.all { it == PackageManager.PERMISSION_GRANTED })
        return true
    }

    private inline fun <T> Cursor?.rows(block: (Cursor) -> T): List<T> {
        val out = ArrayList<T>()
        this?.use { c -> while (c.moveToNext()) out.add(block(c)) }
        return out
    }

    private fun Cursor.str(name: String): String? {
        val i = getColumnIndex(name)
        return if (i < 0 || isNull(i)) null else getString(i)
    }

    private fun Cursor.long(name: String): Long? {
        val i = getColumnIndex(name)
        return if (i < 0 || isNull(i)) null else getLong(i)
    }

    private fun Cursor.int(name: String): Int? {
        val i = getColumnIndex(name)
        return if (i < 0 || isNull(i)) null else getInt(i)
    }

    private fun calendars(activity: Activity): List<Map<String, Any?>>? {
        if (!granted(activity, Manifest.permission.READ_CALENDAR)) return null
        return activity.contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            arrayOf(
                CalendarContract.Calendars._ID,
                CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
                CalendarContract.Calendars.ACCOUNT_NAME,
                CalendarContract.Calendars.ACCOUNT_TYPE,
                CalendarContract.Calendars.CALENDAR_COLOR,
                CalendarContract.Calendars.VISIBLE,
            ),
            null,
            null,
            null,
        ).rows { c ->
            mapOf(
                "id" to c.long(CalendarContract.Calendars._ID),
                "title" to c.str(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME),
                "account" to c.str(CalendarContract.Calendars.ACCOUNT_NAME),
                "accountType" to c.str(CalendarContract.Calendars.ACCOUNT_TYPE),
                "color" to c.int(CalendarContract.Calendars.CALENDAR_COLOR),
                "visible" to (c.int(CalendarContract.Calendars.VISIBLE) == 1),
            )
        }
    }

    private fun events(activity: Activity, start: Long, end: Long, calendars: List<Long>): List<Map<String, Any?>>? {
        if (!granted(activity, Manifest.permission.READ_CALENDAR)) return null
        if (calendars.isEmpty() || end <= start) return emptyList()
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, start)
            ContentUris.appendId(it, end)
        }.build()
        val placeholders = calendars.joinToString(",") { "?" }
        val rows = activity.contentResolver.query(
            uri,
            arrayOf(
                CalendarContract.Instances.EVENT_ID,
                CalendarContract.Instances.TITLE,
                CalendarContract.Instances.BEGIN,
                CalendarContract.Instances.END,
                CalendarContract.Instances.ALL_DAY,
                CalendarContract.Instances.CALENDAR_ID,
                CalendarContract.Instances.EVENT_LOCATION,
                CalendarContract.Instances.DISPLAY_COLOR,
            ),
            "${CalendarContract.Instances.CALENDAR_ID} IN ($placeholders)",
            calendars.map { it.toString() }.toTypedArray(),
            "${CalendarContract.Instances.BEGIN} ASC",
        ).rows { c ->
            mapOf(
                "id" to c.long(CalendarContract.Instances.EVENT_ID),
                "title" to c.str(CalendarContract.Instances.TITLE),
                "start" to c.long(CalendarContract.Instances.BEGIN),
                "end" to c.long(CalendarContract.Instances.END),
                "allDay" to (c.int(CalendarContract.Instances.ALL_DAY) == 1),
                "calendar" to c.long(CalendarContract.Instances.CALENDAR_ID),
                "location" to c.str(CalendarContract.Instances.EVENT_LOCATION),
                "color" to c.int(CalendarContract.Instances.DISPLAY_COLOR),
            )
        }
        // The reminder before each event, as the time to get there: the
        // shortest one from 5 minutes to 3 hours (a day ahead is no journey).
        val ids = rows.mapNotNull { it["id"] as Long? }.distinct()
        val lead = HashMap<Long, Int>()
        for (chunk in ids.chunked(400)) {
            activity.contentResolver.query(
                CalendarContract.Reminders.CONTENT_URI,
                arrayOf(CalendarContract.Reminders.EVENT_ID, CalendarContract.Reminders.MINUTES),
                "${CalendarContract.Reminders.EVENT_ID} IN (${chunk.joinToString(",") { "?" }})",
                chunk.map { it.toString() }.toTypedArray(),
                null,
            )?.use { c ->
                while (c.moveToNext()) {
                    val id = c.getLong(0)
                    val minutes = c.getInt(1)
                    if (minutes in 5..180) lead[id] = minOf(lead[id] ?: minutes, minutes)
                }
            }
        }
        return rows.map { r -> lead[r["id"] as Long?]?.let { r + ("reminder" to it) } ?: r }
    }

    private fun provider(activity: Activity, key: String): String? {
        val p = taskProviders[key] ?: return null
        if (!installed(activity, p.first) || !granted(activity, p.second)) return null
        return p.first
    }

    private fun taskLists(activity: Activity, key: String): List<Map<String, Any?>>? {
        val authority = provider(activity, key) ?: return null
        return activity.contentResolver.query(
            Uri.parse("content://$authority/tasklists"),
            arrayOf("_id", "list_name", "list_color", "account_name", "visible"),
            null,
            null,
            null,
        ).rows { c ->
            mapOf(
                "id" to c.long("_id"),
                "title" to c.str("list_name"),
                "color" to c.int("list_color"),
                "account" to c.str("account_name"),
            )
        }
    }

    /// Open tasks of the lists, plus tasks finished since [doneSince].
    private fun tasks(activity: Activity, key: String, lists: List<Long>, doneSince: Long): List<Map<String, Any?>>? {
        val authority = provider(activity, key) ?: return null
        if (lists.isEmpty()) return emptyList()
        val placeholders = lists.joinToString(",") { "?" }
        val columns = arrayOf("_id", "list_id", "title", "status", "due", "dtstart", "priority", "completed", "is_allday", "description")
        fun query(cols: Array<String>) = activity.contentResolver.query(
            Uri.parse("content://$authority/tasks"),
            cols,
            "list_id IN ($placeholders) AND (status IS NULL OR status < 2 OR (status = 2 AND completed >= ?))",
            (lists.map { it.toString() } + doneSince.toString()).toTypedArray(),
            "due ASC",
        )
        // Subtasks point at their parent; not every task app has the column.
        val cursor = try {
            query(columns + "parent_id")
        } catch (e: Exception) {
            query(columns)
        }
        return cursor.rows { c ->
            mapOf(
                "id" to c.long("_id"),
                "list" to c.long("list_id"),
                "title" to c.str("title"),
                "status" to c.int("status"),
                "due" to c.long("due"),
                "start" to c.long("dtstart"),
                "priority" to c.int("priority"),
                "completed" to c.long("completed"),
                "allDay" to (c.int("is_allday") == 1),
                "description" to c.str("description"),
                "parent" to c.long("parent_id"),
            )
        }
    }

    private fun setDone(activity: Activity, key: String, id: Long, done: Boolean): Boolean {
        val p = taskProviders[key] ?: return false
        if (!granted(activity, p.third)) return false
        val values = ContentValues().apply {
            put("status", if (done) 2 else 0)
            if (done) {
                put("completed", System.currentTimeMillis())
                put("percent_complete", 100)
            } else {
                putNull("completed")
                put("percent_complete", 0)
            }
        }
        val uri = ContentUris.withAppendedId(Uri.parse("content://${p.first}/tasks"), id)
        return activity.contentResolver.update(uri, values, null, null) > 0
    }
}
