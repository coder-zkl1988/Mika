package com.wangzan101.mika.enterprise

import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import okhttp3.Request

internal suspend fun HarnessAccount.feishu(
    user: HarnessIdentity,
    path: String,
    body: JsonObject? = null,
    key: String = UUID.randomUUID().toString(),
): JsonObject {
    return authorized(user) { s ->
        api.request(s.origin, "/messaging/feishu/$path", s.access, body, key).obj("data")
            ?: invalid()
    }
}

internal suspend fun HarnessAccount.feishuFile(
    user: HarnessIdentity,
    task: String,
    file: String,
): ByteArray =
    authorized(user) { s ->
        require(listOf(task, file).all { it.matches(Regex("[a-zA-Z0-9_-]{1,128}")) })
        val request =
            Request.Builder()
                .url(s.origin + HARNESS_ROOT + "/messaging/feishu/tasks/$task/files/$file")
                .header("Authorization", "Bearer " + s.access)
                .build()
        withContext(Dispatchers.IO) {
            api.http.newCall(request).execute().use { response ->
                if (response.code == 401) throw HarnessFailure(HarnessIssue.Expired, 401)
                if (!response.isSuccessful) invalid()
                val source = response.body?.source() ?: invalid()
                if (source.request(32 * 1024 * 1024L + 1)) invalid()
                source.readByteArray()
            }
        }
    }
