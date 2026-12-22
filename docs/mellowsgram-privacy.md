# How Mellowsgram features handle data

The main README focuses on what the app does. These details explain optional features before you turn them on.

## Local history

- The deleted-message archive and edit history are stored on your device, separately for each account. They do not sync between devices.
- The archive can keep messages the app received before they were deleted. It cannot recover messages that were never on your device.
- The archive does not copy media files. Photos and videos can be opened only while the resource is still available locally or through Telegram.
- Secret chats, ephemeral messages and other privacy-sensitive content are excluded from the archive.

## Ghost Mode

Ghost Mode controls actions the client sends to Telegram, including read receipts, story views, online status and typing indicators. It applies to new actions after you enable it and cannot undo information Telegram already received. It does not guarantee complete invisibility, and Telegram's terms still apply.

## Bark notifications

Background notifications are optional. They require Bark and a compatible relay. The relay decrypts Telegram Web Push content before forwarding it to Bark, so the relay operator can see notification text. Leave this feature off if that setup does not work for you.

Mellowsgram is independent and is not affiliated with Telegram or AyuGram.
