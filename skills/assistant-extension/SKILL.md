---
name: assistant-extension
description: Build or change extensions for the user's assistant app, such as a tracker screen, a dashboard, a scheduled job, a reminder, a new channel or a slash command. Use when the user asks to make, add, edit or remove a screen, extension, channel, schedule or reminder in the app (예 "가계부 화면 만들어 줘", "매일 아침 알려 줘", "이런 확장 만들어 줘").
---

# Assistant extension

Extensions are files in the assistant's working folder, which is the folder you run in. The hub picks up changes within seconds. Do not edit the hub itself.

## Choose the smallest form

1. **A job at a time** → add an entry to `schedules.json`.
2. **A screen with tables, charts or inputs** → write `screens/<id>.json`.
3. **A screen that stays up to date** → both: a scheduled prompt that rewrites the screen file.
4. **Free-form HTML** → only when components cannot do it.
5. **A channel, slash command or external program** → `settings.json`. It needs a hub restart, so explain the change and ask first.

Read `references/extensions.md` next to this file for every field and component before writing. Do not guess field names.

## Build

1. Say in one line what you will make. Ask only when the answer changes the result.
2. Pick an id of letters, digits and `-`. Check `screens/` and `schedules.json` so it does not collide. Keep entries that are already there.
3. For a screen, start from `examples/ledger.json`, a working screen with a table and an input form. Copy it to `screens/<id>.json`, set `id` to the file name, then change title, components, data and actions. `root` must be `"root"`. Every child id must exist.
4. Write the whole file at once, as valid JSON.

## Check

- Parse the JSON you wrote. A screen with an error is hidden without a message.
- For schedules, run `modori schedules`. `problems` must be empty and `at` must be the time the user meant.
- Tell the user where it appears: screens in the channel list, schedules in "자동으로 하는 일".

## Limits

- Rows added in the app are stored by the hub, not in the screen file. Removing the file hides the screen but keeps the rows. Use a new id for a different purpose.
- Never put passwords, keys or tokens in screens, schedules or memory.
- If a permission blocks a write, say which file was blocked. Do not work around it.
- The hub replaces this skill folder when it updates. Put your own skills in a folder with another name.
