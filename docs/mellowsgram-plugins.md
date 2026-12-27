# Mellowsgram JavaScript plugins

A plugin is a UTF-8 JavaScript file with a `.plugin` extension and a JSON manifest in its opening comment. Install it from a Telegram document or **Mellowsgram Settings → Plugins → Import .plugin file**. The installation dialog lists permissions and approved network domains. An update replaces the previous file only after confirmation.

Start with [the example plugin](../examples/hello.plugin). After installing it, long-press one regular message: **Hello from plugin** should appear with a hand icon. The action writes to the app log. Turn off the plugin in **Settings → Plugins** and the action should disappear. The row also has a settings button when controls are declared and an information button showing the ID, version, description, permissions, domains, and errors.

## Manifest

```javascript
/* mellowsgram-plugin
{
  "id": "example.hello",
  "name": "Hello Plugin",
  "version": "1.1.0",
  "apiVersion": 1,
  "description": "A small example",
  "permissions": ["messages.read", "ui.menu", "ui.settings", "storage"],
  "settings": [
    {"id": "rememberChat", "title": "Remember chat", "defaultValue": true},
    {"id": "volume", "title": "Volume", "type": "slider", "min": 0, "max": 100, "step": 5, "defaultValue": 50},
    {"id": "reset", "title": "Reset", "type": "button"}
  ]
}
*/
```

The supported setting types are `switch` (the default, with a boolean `defaultValue`), `slider` (numeric `min`, `max`, `step`, and `defaultValue`), and `button` (no value). At most 20 settings are accepted. Old plugins using only boolean settings still work. A button emits `settings.button` with `{key}`; a switch or slider emits `settings.changed` with `{key, value}`. `Mellowsgram.settings.get(key)` returns a boolean or number for value controls.

Unknown permissions, malformed settings, and unsupported API versions cause installation to fail. API versions 1–3 are accepted. Version 3 adds the generated Swift hook catalog and scoped application objects. The runtime checks permissions before exposing each event or operation. Declaring a permission does not automatically grant an unrelated capability.

| Permission | Capability | Dangerous |
| --- | --- | --- |
| `messages.read` | Receive local message events with text and IDs | Yes |
| `messages.send` | Send text as an open account | Yes |
| `ui.menu` | Add message menu actions | No |
| `ui.settings` | Show controls and receive settings events | No |
| `storage` | Persist JSON values locally | No |
| `mtproto.intercept` | Inspect and synchronously replace MTProto bytes | Yes |
| `network` | Send HTTPS requests to manifest domains | Yes |
| `hooks.methods` | Register `before`, `after`, and `replace` hooks at exposed hook points | Yes |
| `native.reflection` | Enumerate Objective-C classes and call broker-registered native handles | Yes |
| `native.fullAccess` | Full Mellowsgram runtime broker and hook-registry access | **Critical** |
| `ui.dialogs` | Show alerts and text prompts | Yes |
| `ui.custom` | Show declarative plugin forms | Yes |
| `media.local` | Import, create and display plugin-owned local media | Yes |

When a plugin requests dangerous permissions, the installation dialog warns the user to verify its publisher. The information button repeats the full permission list. Plugins do not get network access just because they can read messages or intercept MTProto.

`native.fullAccess` is never enabled by installation. A second confirmation in the plugin information screen is required, and installing an updated file resets that consent. Full access is limited to the Mellowsgram broker and registered hook points: it is not a jailbreak, does not expose Keychain, other app containers, other processes, arbitrary pointers, variadic calls, or unsupported native structures.

## Events and actions

Register synchronous handlers with `Mellowsgram.on(event, handler)`:

| Event | Permission | Payload |
| --- | --- | --- |
| `message.added` | `messages.read` | Account, chat, message and author IDs; text, timestamp, incoming flag |
| `message.edited` | `messages.read` | Same, with `previousText` |
| `message.deleted` | `messages.read` | Snapshot immediately before deletion |
| `menu.<id>` | `ui.menu` | Account, chat and message IDs |
| `settings.changed` | `ui.settings` | Setting `key` and new boolean or numeric `value` |
| `settings.button` | `ui.settings` | Pressed button `key` |
| `mtproto.request` | `mtproto.intercept` | Method name and TL payload as base64 |
| `mtproto.response` | `mtproto.intercept` | Method name and TL response body as base64 |

IDs are strings except `messageId` and `namespace`, which are 32-bit integers. Message events fire after the local database transaction commits; handlers run on the plugin's own serial queue and cannot cancel the transaction.

`Mellowsgram.menu.add(id, title, {icon: "star.fill"})` adds an action to the menu of one selected regular message. `icon` is an optional **SF Symbol name**; if it is omitted or not available on the current iOS version, a puzzle-piece icon appears. Embedded PNG or SVG icons are not currently supported. IDs may contain letters, digits, `_`, or `-`, up to 60 characters; each plugin can add up to 20 actions.

`Mellowsgram.sendText(accountId, peerId, text)` needs `messages.send`, accepts up to 4096 characters, and uses an account currently open in the app.

`Mellowsgram.storage.get(key)` and `.set(key, JSONValue)` need `storage`. Each value is limited to 64 KB and each plugin to 256 KB total. `Mellowsgram.log(text)` writes a short line to app logs.

## Network requests

Declare `network` and an exact list of HTTPS hostnames in `networkDomains`:

```javascript
/* mellowsgram-plugin
{
  "id": "example.weather",
  "name": "Weather",
  "version": "1.0.0",
  "apiVersion": 1,
  "permissions": ["network", "ui.menu"],
  "networkDomains": ["api.example.org"]
}
*/

Mellowsgram.menu.add("weather", "Check weather", {icon: "cloud.sun"});
Mellowsgram.on("menu.weather", () => {
  Mellowsgram.network.request("https://api.example.org/forecast", {method: "GET"}, result => {
    if (result.error) Mellowsgram.log(result.error);
    else Mellowsgram.log(`HTTP ${result.status}: ${result.body}`);
  });
});
```

`Mellowsgram.network.request(url, options, callback)` is asynchronous. `options` accepts `method` (`GET` or `POST`), a UTF-8 `body` for POST, and `headers` containing only `Accept` and `Content-Type`. The callback receives `{status, body, base64}` or `{error}`. The host checks the hostname against `networkDomains` on **every request**. It rejects HTTP, credentials in URLs, nonstandard ports, and redirects. Cookies and credential storage are disabled. Requests time out after 10 seconds, with a 64 KB request body, 256 KB response, four concurrent requests, and 60 requests per minute per plugin. These limits prevent a plugin from reaching arbitrary hosts; users should still inspect code from unfamiliar publishers before granting network access.

## MTProto interception

Handlers may inspect `method` and `base64`. To replace a TL-serialized payload, return `{base64: "..."}` synchronously; return `undefined` to keep the original bytes.

```javascript
Mellowsgram.on("mtproto.request", event => {
  if (event.method !== "messages.getHistory") return;
  Mellowsgram.log(`Request ${event.method}: ${event.base64.length} base64 characters`);
});
```

Payloads are limited to 64 KB. Each plugin has 35 ms to answer; a timeout disables it and leaves the original bytes in place. The network bridge has a final 50 ms deadline. Invalid replacement bytes can cause TL parsing errors or rejected RPCs. Test modifications against specific methods and TL constructors.

This is Mellowsgram's own JavaScript format; Exteragram Python and AyuGram desktop plugins do not load directly. There is no general JavaScript `fetch` or filesystem API exposed by this host.

## Hooks, reflection, and UI (API v2)

Hooks run in deterministic `pluginId` order and are guarded against recursion. A plugin that throws or exceeds a callback deadline is disabled without taking down the app. A hook returns `{args}` from `before`, `{result}` from `after`, or `{result}` from `replace`:

```javascript
const entries = Mellowsgram.hooks.catalog({query: "openHashtag", limit: 100});
const entry = entries.find(item => item.selector.startsWith("openHashtag__"));
if (entry) {
  const hook = Mellowsgram.hooks.add({
    className: entry.className,
    selector: entry.selector,
    phase: "before",
    handler: ({args}) => ({args})
  });
  // Call hook.remove() when the hook is no longer needed.
}
```

Generated Swift hooks require both the separately approved `native.fullAccess` permission and the **Experimental Swift hooks** switch in Plugins. The switch is off by default. Search the catalog with `hooks.catalog({query, offset, limit})`. Each entry contains `className`, `selector`, `arguments`, and `result`. Selectors include a stable signature hash. The catalog is generated from TelegramUI sources during the device CI build. Ordinary source indexing uses an empty catalog.

The generator covers concrete member functions, including overrides and async, throwing, generic, callback, and `inout` signatures. The catalog exposes `argumentLabels`, `mutableArguments`, `canReplaceResult`, and `requiresMessageRead` alongside the types. Unsupported values and callbacks appear as `null` and pass through unchanged. Variadic, autoclosure, actor-isolated, and some ownership-sensitive signatures are skipped. Invalid replacements fall back to the original typed value. Hooks execute in plugin ID order and registration order within a plugin. A replacement must return `{result: value}`.

### Named chat UI hooks

Use `Mellowsgram.hooks.add({name, handler})` with `hooks.methods` and `messages.read`. `message.actions` also requires `ui.menu`. These hooks change the local presentation. They do not edit the server or database. The handler receives `{name, value}`. Return a replacement value or `undefined` to leave it unchanged. The returned handle has `remove()`.

| Name | Value and behavior |
| --- | --- |
| `history.project` | Array of `{key, text, timestamp, authorId, incoming}`. Return original keys or new local descriptors. The client orders rows by timestamp. Processing is in chunks of 128. |
| `message.render` | Scoped `EngineMessage` snapshot. Return a modified snapshot with its `$ref` intact. The same field and validation rules as the Swift message bridge apply. The original timestamp and ID are retained to keep history sorted. |
| `message.status` | `{messageKey, status, dateText}`. Change the displayed date or outgoing status to `sent`, `read`, `sending` or `failed`. Incoming status remains incoming. |
| `message.actions` | Array of `{id, title}` descriptors. Keep, reorder, rename or omit native entries. Append `{id: "plugin:your.id.action", title, icon}` for a new action. Listen for `message.action` with `{id, messageKey}`. Events are delivered to plugins with message and menu permission, so use a unique ID. |
| `chat.lifecycle` | Observational `{phase, peerId, threadId}`. Phases are `open`, `update` and `close`. Updates can occur more than once during history layout. Returned values are ignored. |
| `media.resolve` | `{messageKey, media}` with scoped media snapshots. Return a reordered or edited `media` array, `localMedia: token` for a plugin-owned file, or `imageBytes: {$bytes: "base64"}` for a small local image. Inline image data is limited to 64 KiB and 4096 pixels per side. Invalid replacements are ignored. |

A message key is a string in `peerId:namespace:id` format. Peer and thread IDs are decimal strings. Scoped references are valid only during the callback. UI hooks can run frequently, so keep handlers short. See [the complete example](../examples/ui-hooks.plugin).

### Local history and media

The `history.project` handler also receives `context: {peerId, threadId, localFrom, localUntil}`. The last two fields delimit the chunk's timestamp range, with an inclusive lower bound and exclusive upper bound. A null bound is open. Append a descriptor such as `{localId: "note-1", text: "Hello", timestamp: 1790000000, incoming: true}` to insert a local row. Use a unique, stable `localId` per plugin and chat. The client derives the native message ID and stable ID from that identity. Timestamps are integer Unix seconds. Set `kind: "separator"` for a service-style divider. An optional `authorId` selects a peer already available in the loaded history. An optional `localMedia` token attaches a plugin-owned resource. These rows exist only in the presentation layer and are never sent to Telegram. Rows outside the currently loaded history range appear when that range is available.

The hook may run once per chunk. Use the timestamp bounds to select local rows for that chunk. Each return array accepts at most 256 items, including original rows. Duplicate local IDs are merged. After changing plugin storage, call `Mellowsgram.history.refresh()` to rebuild the history, including inserted and removed rows. The chat object's `refreshHistory()` also requests a rebuild. `chat.refresh()` without a message ID rebuilds history and updates visible rows. Refresh requests made inside a synchronous UI hook are ignored. Local rows do not expose Telegram's message context menu.

With `media.local`, use `await Mellowsgram.media.pick(kind, {title})` to let the user select a file. Supported kinds are `photo`, `video`, `voice`, `videoNote` and `document`. Cancellation returns `null`. The returned record contains `token`, `kind`, `name`, `mimeType`, `size` (decimal bytes), and when available `width`, `height` and `duration` in seconds. File paths are never exposed to JavaScript.

For generated files, `await Mellowsgram.media.create({kind, name, base64})` accepts raw base64. For larger files use `begin(kind, name)`, `append(stagingToken, base64Chunk)`, and `await finish(stagingToken)`. Each chunk must be independently encoded and at most 64 KiB after decoding. Call `cancel(stagingToken)` on failure. Files are limited to 1 GiB, with a 2 GiB and 256-file limit per plugin and a 4 GiB and 1024-file limit across plugins. Photos are limited to 16 megapixels and 8192 pixels per side. Failed imports return `null` on finish. `list()` returns the plugin's records and `remove(token)` deletes one. Resources persist across restarts and are removed when the plugin is uninstalled.

Return `{...value, localMedia: token}` from `media.resolve` to replace a message's displayed media. See [the local history example](../examples/local-history.plugin) for adding notes and importing a photo.

```javascript
const hook = Mellowsgram.hooks.add({
  name: "message.render",
  handler: ({value}) => value.text.startsWith("[draft]")
    ? {...value, text: value.text.slice(7)}
    : undefined
});
// hook.remove();
```

### Swift values

Hooks expose typed snapshots for messages, all peer kinds, media, common message attributes, rendered peers, presence, reply quotes, and files. Optional values, arrays, and string-keyed dictionaries are supported. Other concrete Codable value types use a scoped JSON projection when possible. Non-Codable values and classes without an adapter remain opaque references that can be passed back unchanged. The catalog's `mutableArguments` and `canReplaceResult` indicate whether the wrapper accepts a replacement. They do not guarantee that every field of a value can be edited.

Message snapshots include `text`, `timestamp`, `stableVersion`, `author`, `authorId`, flags, tags, grouping and thread information, forwarding information, attributes, media, peers, and associated messages. The message ID and stable ID remain read-only. You can edit an author snapshot or set `authorId` to an existing peer in the snapshot. Peer snapshots expose fields for users, groups, channels, communities, and secret chats. Access hashes and secret-chat encryption state are kept native. File snapshots expose MIME type, size, attributes, previews, and alternative representations. Media snapshots expose typed fields for images, files, contacts, locations, dice, polls, invoices, giveaways, stories, widgets, and other built-in kinds. Nested values may remain opaque when they have no adapter. Widget payloads and private server identifiers are preserved natively.

Keep `$ref`, `$type`, and read-only fields when returning a snapshot. References expire when the hooked invocation ends. A plugin cannot construct a native message from a new JavaScript object or reuse a reference in a later call. `PeerId` is a decimal string. `MessageId` has `$type: "MessageId"`, `peerId`, `namespace`, and `id`.

A Codable value has `$type: "Swift:…"`, `$ref`, `encoding: "json"`, and a `value` projection. Edit the projection and return the same reference. Large integers inside JSON projections use `{"$integer":"…"}` to preserve precision. An opaque value uses `encoding: "opaque"` and can only be passed back unchanged. Unsupported projections fall back to opaque references. Hooks involving dynamically bridged types conservatively require `messages.read` in addition to `native.fullAccess`.

For example, an `after` hook can return a modified copy of a message:

```javascript
const entry = Mellowsgram.hooks.catalog({query: "messageInCurrentHistoryView", limit: 200})
  .find(x => x.className === "TelegramUI.ChatHistoryListNodeImpl" && x.argumentLabels[0] === "_");
if (entry) {
  Mellowsgram.hooks.add({
    className: entry.className,
    selector: entry.selector,
    phase: "after",
    handler: ({result}) => result ? {result: {...result, text: "[Preview] " + result.text}} : undefined
  });
}
```

This changes the value returned to the caller in memory. It does not edit the database or send an edit to Telegram. Changing plain text removes its existing text-entity attributes to avoid invalid offsets. Text changes on messages with a rich-text page are rejected. Use `objects.get` and the chat/message `refresh` method to request a redraw when appropriate. See [the message hook example](../examples/swift-message-hooks.plugin).

Native values are limited to `null`, booleans, finite numbers, strings, base64 byte objects, arrays, dictionaries, and opaque handles. Integers outside JavaScript's safe range use decimal strings. The broker rejects raw pointers, variadic calls, and unregistered selectors. Objective-C classes can be inspected with `Mellowsgram.native.classes()` and `Mellowsgram.native.describe(className, selector)`. These operations do not make arbitrary Objective-C methods callable.

### Application objects

With full access, request a scoped handle for the currently visible chat, its peer profile, or a loaded message. Message access also requires `messages.read`. IDs in the request are strings.

~~~javascript
const chat = await Mellowsgram.objects.get("chat");
try {
  const snapshot = Mellowsgram.native.call(chat.handle, "snapshot", []);
  Mellowsgram.log(JSON.stringify(snapshot));
  Mellowsgram.native.call(chat.handle, "refresh", []);
} finally {
  Mellowsgram.native.release(chat.handle);
}

const message = await Mellowsgram.objects.get("message", {id: "123", namespace: "0"});
try {
  Mellowsgram.log(JSON.stringify(Mellowsgram.native.call(message.handle, "snapshot", [])));
} finally {
  Mellowsgram.native.release(message.handle);
}
~~~

`profile` supports `snapshot`. `chat` and `message` also support `refresh`, which schedules a UI redraw on the main queue. Snapshots are immutable and reflect the state at acquisition. A new handle obtains a fresh snapshot. Handles belong to the requesting plugin and expire on disable; release them when finished. Message lookup is limited to the currently loaded chat history.

Dialogs and forms are declarative and return promises. All presentation happens on the main thread and is cancelled when a plugin is disabled:

```javascript
await Mellowsgram.ui.alert({title: "Plugin", message: "Finished"});
const confirmed = await Mellowsgram.ui.confirm({title: "Plugin", message: "Continue?"});
const name = await Mellowsgram.ui.prompt({title: "Rename", placeholder: "New name"});
const values = await Mellowsgram.ui.form({
  title: "Settings",
  fields: [
    {type: "text", id: "name", title: "Name"},
    {type: "switch", id: "enabled", title: "Enabled"},
    {type: "slider", id: "limit", title: "Limit", min: 1, max: 100, step: 1}
  ]
});
```

## Safe Mode and crash recovery

The Plugins screen has a global Safe Mode switch. It blocks every runtime while preserving each plugin's logical enabled state; turning it off recreates the runtimes that were enabled before the block. Disabling an individual plugin while Safe Mode is active stays disabled.

Before loading a plugin or entering JavaScript, MTProto, reflection, hook, or UI code, Mellowsgram writes a small atomic execution marker. If the process crashes with that marker left behind, the next launch enters Safe Mode and labels that plugin as a **likely** culprit. A newly delivered crash report without a marker also enables Safe Mode, but the culprit remains unknown. The recovery alert never turns Safe Mode off automatically.
