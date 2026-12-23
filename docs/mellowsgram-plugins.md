# Mellowsgram JavaScript plugins

Plugins use JavaScriptCore in the main app. A plugin is a UTF-8 JavaScript file with a `.plugin` extension and a manifest comment at the top. Install from a Telegram document or **Mellowsgram Settings → Plugins → Import .plugin file**. The app shows the plugin name, version, permissions, and a warning before installation. Installing an update replaces the previous file and runs the new version only after confirmation.

```javascript
/* mellowsgram-plugin
{
  "id": "example.hello",
  "name": "Hello Plugin",
  "version": "1.0.0",
  "apiVersion": 1,
  "description": "Adds a message menu action",
  "permissions": ["messages.read", "ui.menu", "ui.settings", "storage"],
  "settings": [{"id": "rememberChat", "title": "Remember the last chat", "defaultValue": true}]
}
*/

Mellowsgram.menu.add("hello", "Hello from plugin");
Mellowsgram.on("menu.hello", event => {
  Mellowsgram.log(`Opened in chat ${event.peerId}`);
});

Mellowsgram.on("message.added", event => {
  if (Mellowsgram.settings.get("rememberChat")) {
    Mellowsgram.storage.set("lastChat", event.peerId);
  }
});
```

## API v1

`Mellowsgram.on(event, handler)` registers a synchronous handler. Available events:

| Event | Permission | Payload |
| --- | --- | --- |
| `message.added` | `messages.read` | Account, chat, message and author IDs; text, timestamp, incoming flag |
| `message.edited` | `messages.read` | Same, with `previousText` |
| `message.deleted` | `messages.read` | Snapshot immediately before deletion |
| `menu.<id>` | `ui.menu` | Account, chat and message IDs |
| `settings.changed` | `ui.settings` | Setting `key` and new boolean `value` |
| `mtproto.request` | `mtproto.intercept` | Method name and TL payload as base64 |
| `mtproto.response` | `mtproto.intercept` | Method name and TL response body as base64 |

IDs are strings except `messageId` and `namespace`, which are 32-bit integers. Message events fire after the local database transaction commits. Handlers run on the plugin's own serial queue. They cannot cancel a database transaction.

`Mellowsgram.menu.add(id, title)` registers a message context menu action. Register `Mellowsgram.on("menu." + id, handler)` to handle taps. IDs contain letters, digits, `_` or `-` and may have up to 60 characters; each plugin can add up to 20 actions.

`Mellowsgram.sendText(accountId, peerId, text)` sends a text message. Requires `messages.send`. It accepts a message up to 4096 characters and uses an account currently open in the app.

`Mellowsgram.storage.get(key)` and `.set(key, JSONValue)` provide local persistent JSON storage. Requires `storage`. Each value is limited to 64 KB, and total storage is limited to 256 KB per plugin.

Declare up to 20 toggle settings in `manifest.settings` with an `id`, `title`, and boolean `defaultValue`. Include `ui.settings` in permissions. `Mellowsgram.settings.get(id)` returns the current value; the plugin detail screen has a **Configure** button, and changes emit `settings.changed`.

`Mellowsgram.log(text)` writes a short line to app logs.

## MTProto interception

A handler can inspect the `method` and `base64` fields. To replace the TL-serialized payload, return `{base64: "..."}` synchronously. Return `undefined` to keep the original bytes. For example:

```javascript
Mellowsgram.on("mtproto.request", event => {
  if (event.method !== "messages.getHistory") return;
  Mellowsgram.log(`Request ${event.method}: ${event.base64.length} base64 characters`);
});
```

The host processes payloads up to 64 KB. Each plugin has 35 ms to answer; a timeout disables it and leaves the original bytes in place. The network bridge has a final 50 ms deadline. Invalid replacement bytes can cause TL parsing errors or rejected RPCs. Plugins should test changes against specific methods and TL constructors. There is no general JavaScript `fetch` or filesystem API exposed by this host.

This API uses Mellowsgram's own JS format; Exteragram Python and AyuGram desktop plugins do not load directly.
