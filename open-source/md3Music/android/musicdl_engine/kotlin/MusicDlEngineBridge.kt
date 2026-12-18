package com.md3music.md3music.musicdl

import org.json.JSONObject

/**
 * A 路（本地内嵌 Python）的 Kotlin 协议入口。
 *
 * 该文件目前放在 android/musicdl_engine/kotlin/，不进入正式 sourceSets；
 * 真正启用时再接入 Chaquopy 与 MethodChannel。业务层只依赖
 * lib/services/musicdl/engines/local_python_engine.dart，删除本目录即可清理。
 */
class MusicDlEngineBridge {
    fun handle(method: String, args: Map<String, Any?>): String {
        val request = JSONObject()
        request.put("op", method)
        args.forEach { (k, v) -> request.put(k, v) }
        return handleJson(request.toString())
    }

    private fun handleJson(payload: String): String {
        // 接入 Chaquopy 后替换为：
        // Python.getInstance().getModule("musicdl_worker").callAttr("handle_json", payload).toString()
        return "{\"ok\":false,\"error\":\"python_engine_not_wired\"}"
    }
}
