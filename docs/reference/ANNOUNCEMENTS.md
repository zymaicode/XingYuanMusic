# 公告静态 JSON 部署说明

客户端首版读取固定地址：

```text
https://chuanyunyunzang.art/xy-sources/announcements.json
```

## 服务端放置

把公告 JSON 上传到服务器已有的静态目录：

```text
/opt/xy-sources/announcements.json
```

Caddy 已经暴露 `/xy-sources/*`，不需要新增路由。建议先写临时文件再原子替换，保留上一份备份。

## 格式

完整示例见 [announcements.example.json](announcements.example.json)。顶层结构：

```json
{
  "schema": 1,
  "updatedAt": "2026-12-18T06:00:00Z",
  "items": []
}
```

公告字段：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| id | 是 | 唯一且稳定；已读状态按它记录 |
| title | 是 | 标题 |
| content | 是 | Markdown 正文 |
| level | 否 | normal / important / urgent，默认 normal |
| publishedAt / expiresAt | 否 | UTC ISO8601；过期后不弹窗/不显示横幅，但仍在公告中心历史中 |
| minBuild / maxBuild | 否 | 版本范围；留空表示 Android 全量 |
| platforms | 否 | 平台数组，例如 ["android"]；留空表示全部平台 |
| pinned | 否 | 置顶排序 |
| media | 否 | 图片/视频数组，type 为 image 或 video，URL 只接受 https |
| actions | 否 | 动作数组，type 支持 url / route / copy / update |

## 展示规则

- normal：发现页横幅 + 公告中心；用户关闭横幅或打开详情后记为已读。
- important / urgent：冷启动或回前台时弹出对话框；与其他弹窗/引导/协议页冲突时自动跳过。
- 公告中心展示服务端返回的当前和历史公告；过期公告标记“已过期”。
- 客户端 15 分钟内不重复拉取；断网时使用上次缓存，不显示错误。

## 发布方式

当前使用静态文件发布：修改 JSON 后上传覆盖服务器文件即可。管理端 API 与发布后台留待后续阶段。
