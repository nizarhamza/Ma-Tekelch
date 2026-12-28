package com.yakel.yakel

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.PersistableBundle
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Asks the server for news while the app is closed: every minute for a while after
 * leaving the app, then every 15 minutes, which is the most that Android allows.
 */
class NewsJob : JobService() {
    override fun onStartJob(job: JobParameters): Boolean {
        val settings = Notices.settings(this)
        if (settings == null) {
            stop(this)
            return false
        }
        val left = job.extras.getInt(LEFT)
        thread {
            // An open app hears of news by itself.
            if (!Notices.appVisible) {
                runCatching { ask(settings) }.getOrNull()?.let { Notices.show(this, it) }
                if (job.jobId == OFTEN && left > 0) lookOften(this, left)
            }
            jobFinished(job, false)
        }
        return true
    }

    // The next one asks for the same.
    override fun onStopJob(job: JobParameters) = false

    private fun ask(settings: JSONObject): JSONArray? {
        val url = URL(settings.getString("url") + "/rest/v1/rpc/social_news")
        val connection = url.openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 15_000
            connection.readTimeout = 15_000
            connection.doOutput = true
            connection.setRequestProperty("apikey", settings.getString("key"))
            connection.setRequestProperty("Content-Type", "application/json")
            val question = JSONObject()
                .put("p_key", settings.getString("secret"))
                .put("p_after", settings.optLong("seen"))
            connection.outputStream.use { it.write(question.toString().toByteArray()) }
            if (connection.responseCode != 200) return null
            val answer = connection.inputStream.bufferedReader().use { it.readText() }
            return if (answer.trim() == "null") null else JSONArray(answer)
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        private const val REGULAR = 1
        private const val OFTEN = 2
        private const val LEFT = "left"

        private fun jobs(context: Context) = context.getSystemService(JobScheduler::class.java)

        private fun job(context: Context, id: Int) =
            JobInfo.Builder(id, ComponentName(context, NewsJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)

        fun start(context: Context) {
            val jobs = jobs(context)
            // Setting it again would start the 15 minutes from the beginning.
            if (jobs.allPendingJobs.any { it.id == REGULAR }) return
            jobs.schedule(
                job(context, REGULAR)
                    .setPeriodic(TimeUnit.MINUTES.toMillis(15))
                    .setPersisted(true)
                    .build()
            )
        }

        /** Looks [left] more times, a minute apart. */
        fun lookOften(context: Context, left: Int = 10) {
            if (Notices.settings(context) == null) return
            jobs(context).schedule(
                job(context, OFTEN)
                    .setMinimumLatency(TimeUnit.MINUTES.toMillis(1))
                    // Android waits this long for other work to join in.
                    .setOverrideDeadline(TimeUnit.SECONDS.toMillis(75))
                    .setExtras(PersistableBundle().apply { putInt(LEFT, left - 1) })
                    .build()
            )
        }

        fun stop(context: Context) {
            jobs(context).cancel(REGULAR)
            jobs(context).cancel(OFTEN)
        }
    }
}
