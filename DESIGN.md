---
version: alpha
name: Modori
description: Calm, warm personal-assistant chat app for phone and Mac, Korean first.
colors:
  primary: "#141414"
  on-primary: "#FFFFFF"
  secondary: "#66635D"
  tertiary: "#D97757"
  neutral: "#FCFAF7"
  light:
    background: "#FCFAF7"
    surface: "#FFFFFF"
    surface-sheet: "#F4F1EC"
    surface-input: "#F0EEEA"
    surface-float: "#FFFFFF"
    surface-selected: "#E6E4DF"
    line: "#ECE8E2"
    text: "#1B1B1B"
    text-muted: "#66635D"
    bubble-user: "#F8CFBD"
    action: "#141414"
    on-action: "#FFFFFF"
    link: "#94513B"
    danger: "#C0453A"
    warning: "#B7791F"
    success: "#3F7F4A"
    info: "#3C6FB0"
  dark:
    background: "#0B0B0B"
    surface: "#1C1C1B"
    surface-sheet: "#141413"
    surface-input: "#2C2C2B"
    surface-float: "#2A2A29"
    surface-selected: "#343434"
    line: "#292929"
    text: "#F0EFEC"
    text-muted: "#A3A29A"
    bubble-user: "#502717"
    action: "#F0EFEC"
    on-action: "#0B0B0B"
    link: "#D97757"
    danger: "#E57367"
    warning: "#E0A84A"
    success: "#73B57E"
    info: "#7CA6DE"
typography:
  title-lg:
    fontFamily: Pretendard
    fontSize: 20px
    fontWeight: 600
    lineHeight: 28px
    letterSpacing: -0.1px
  title-md:
    fontFamily: Pretendard
    fontSize: 17px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: -0.1px
  body-lg:
    fontFamily: Pretendard
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: -0.1px
  body-md:
    fontFamily: Pretendard
    fontSize: 15px
    fontWeight: 400
    lineHeight: 22px
    letterSpacing: -0.1px
  body-sm:
    fontFamily: Pretendard
    fontSize: 13px
    fontWeight: 400
    lineHeight: 18px
    letterSpacing: -0.1px
  label-lg:
    fontFamily: Pretendard
    fontSize: 15px
    fontWeight: 500
    lineHeight: 22px
    letterSpacing: -0.1px
  label-sm:
    fontFamily: Pretendard
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: -0.1px
  code:
    fontFamily: JetBrains Mono
    fontSize: 13.94px
    fontWeight: 400
    lineHeight: 20.91px
rounded:
  sm: 8px
  md: 12px
  lg: 16px
  xl: 28px
  full: 9999px
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  xxl: 32px
components:
  button-primary:
    backgroundColor: "{colors.light.action}"
    textColor: "{colors.light.on-action}"
    typography: "{typography.label-lg}"
    rounded: "{rounded.full}"
    height: 44px
  button-danger:
    backgroundColor: "{colors.light.danger}"
    textColor: "#FFFFFF"
    typography: "{typography.label-lg}"
    rounded: "{rounded.full}"
    height: 44px
  input:
    backgroundColor: "{colors.light.surface-input}"
    textColor: "{colors.light.text}"
    typography: "{typography.body-lg}"
    rounded: "{rounded.md}"
    height: 48px
  dialog:
    backgroundColor: "{colors.light.surface}"
    textColor: "{colors.light.text}"
    rounded: "{rounded.xl}"
    padding: 24px
    actionsBottomPadding: 20px
    width: 342px
  mac-dialog:
    backgroundColor: "#FFFFFF"
    darkBackgroundColor: "#2E2F33"
    rounded: 14px
    width: 360px
    padding: 24px
  mac-input:
    backgroundColor: "#F0EEEA"
    darkBackgroundColor: "#3A3B40"
    rounded: 8px
    height: 36px
---

# Modori

## Overview

Modori is one person's assistant, used on a phone and a Mac. It should feel like a tidy notebook with warm off-white paper, dark ink and one terracotta accent. Content lies flat on the paper. What the owner can press floats just above it. All interface copy is Korean.

## Colors

- **Ink (#141414)** fills primary actions and the send button in light mode.
- **Warm grey (#66635D)** marks secondary text.
- **Terracotta (#D97757)** is the default accent for the selected menu, switches that are on, focus and text buttons. Nothing else is orange. The user can customize the accent.
- **Paper (#FCFAF7)** is the page background.

Light and dark have the same roles. The tokens above are the phone values. The Mac app shares the warm paper in light mode, a shade lighter, and has cooler neutrals in dark mode: background #FDFCFA / #1E1F22, sidebar #F6F3EE / #2A2B2F, card #FFFFFF / #2E2F33, floating buttons #FFFFFF / #3C3D42, inputs #F0EEEA / #3A3B40, line #ECE8E2 / #424347, text #1B1B1B / #F1F1F3, muted text #66635D / #C7C8CF, user bubble #F9DED1 / #623A2E, accent #B95737 / #FFA383 and danger #B93434 / #FF8989 (light / dark). Its send button is ink in light mode and the accent in dark mode.

In dark mode the same things are cards and floats as in light mode. Shadows do not show there, so each level is one step brighter than the one below it: page, card, float. Do not bring borders back to separate them. Text, muted text and links keep at least 4.5:1 on every surface, and test/surface_test.dart checks it.

Status colors always come with text or an icon.

## Typography

Use Pretendard for interface text and JetBrains Mono for code. Code blocks are 82% of their surrounding text with 1.5 line height. In chat that gives 13.94px on phone and 12.3px on Mac. Inline code is 88%, in the text colour on the selected fill, without an outline. In an answer, headings step down from 135% to 118% to 106% of the text, bold first, then semibold; bullets are muted and semibold. Paragraphs, lists and list items are 76% of the text size apart (13px on phone, 11px on Mac), with more above a heading. A bare web address shows only its site and a short path, such as github.com/example/…/v1.2.3, and opens the whole address. Titles are semibold and short. Body text stays at 15 to 16px on the phone. The Mac app uses the same roles one step smaller (body 13 to 14px, titles 15 to 17px).

## Layout

Use the 4px-based spacing scale. Phone screens have 16px side margins and touch targets of at least 44px. Dialogs use 24px side and top padding and 20px below the actions. Leave 8px between title and description, 20px before a form, 16px between fields and 24px before the buttons. On a phone, dialogs stay above the keyboard and their buttons remain visible.

## Elevation & Depth

There are three levels, all in app/lib/core/ui/surface.dart. None of them has an outline.

- **Page.** Messages, text and lists lie flat on the background.
- **Card** (SoftCard). White, with a faint shadow of 16px blur and 4px offset at 6% black. Files, code, tables, charts, posts, tasks and groups of settings.
- **Float** (FloatSurface, FloatDecoration). White and translucent, with a wide shadow of 28px blur and 8px offset at 10% black. Only for things that are pressed and stay in place: round buttons at the top, the composer and the Mac sidebar. Answer buttons are opaque white capsules with a tighter shadow.

Dialogs and menus use a dim backdrop and one soft shadow in light mode, and only the brighter surface in dark mode.

**Glass.** On iPhone a float shows 72% of its fill (80% in dark mode) over a 20px blur. It is opaque with high contrast or reduced transparency turned on. On the Mac it is always opaque: the blur held up to 39 MB for a window of 1280 by 800. On Android too: the backdrop would be blurred again in every scrolled frame, and that cost has not been measured on the owner's phone. Use the shared widgets and never add a blur to a single screen.

**Edges.** Content that scrolls under floating buttons fades out before it reaches them (ScrollEdge, FloatBar), so two texts are never read on top of each other. The conversation is the exception: it runs on to both edges of the screen, behind the status bar, the header, the whole input section and the system's navigation. There it is only dimmed (EdgeShade), with an eased gradient of the page's own colour that is strongest at the very edge, 88%, and gone where the section ends, so a message stays faintly visible and there is never a line, a band or a solid cover. At rest the newest message stands above the input section, undimmed. The composer stays opaque, and words outside it that messages pass behind (reply, progress, connection, read only, a post's title on the Mac) stand on an opaque capsule.

**Lines.** No line under titles, between columns, around cards or in the sidebar. Lines remain for checkboxes, keyboard focus (not on the composer, where the caret shows it), input errors, inner lines of tables, the left line of a quote, the mark of a chosen color or face, and the separators within a group of settings, which start at the label.

## Shapes

Buttons are full pills on the phone and 8px rounded on the Mac. Code blocks and phone inputs use 12px corners. Mac inputs use 8px. Cards use 18px on the phone and 14px on the Mac, the Mac sidebar 18px, phone dialogs and sheets 28px, and Mac dialogs 14px.

## Motion

Durations and curves come only from app/lib/core/ui/motion.dart: 150ms for a fade in place, 260ms for something that opens or grows, 320ms for a change of page. Use the shared widgets there and never write a duration in a screen. With reduced motion everything changes in one frame. On the Mac what moves only to look alive, the face and moving channel icons, stands still ten seconds after the last key, pointer move or change of mood (Quiet), because motion that never ends keeps three pictures of the window in memory. It goes on at once when something happens.

- **Places.** Another channel crossfades in 150ms. A list and one of its items share a horizontal axis for 320ms, the same for tasks, posts and pages on Android and the Mac. A page fades in over the old one within the first 150ms, and the old one stays until it is covered: there is never a moment with neither to see. Folding never replays it.
- **Rows** above the composer open in 260ms (Unfold), and what is in them fades in the last 150ms. The lines being read stay where they are. Sending clears them at once, because the flying bubble aims at the final layout.
- **Answers in a message.** A button that turns into a field, and a card that turns into its answer, take their new height in 260ms (Resize). What is new fades in and what goes fades out, and the top stays where it is. A line typed into the field grows it at once.
- **Loading.** PhaseSwitcher moves between loading, empty, error and content in 260ms. The spinner waits 300ms. A channel or a menu's page with nothing to show yet draws grey places in its own layout (Skeleton), a grid forum as a grid, with one light band passing over them that stands still with reduced motion. Only a first load waits there: a channel or page read before in this session opens on what it last showed while the newer content loads. A program (HTML) stays covered until something of it is on the screen: by the grey places the first time, and after that by how it looked when it was left. Where the app has no such picture (iPhone, Mac, another window size) the page colour waits 300ms before the grey places come.
- **Sheets and dialogs** come in slower than they go. Android's back preview follows the finger.
- The panel of handed-over work comes and goes beside the conversation in 260ms, with its button. The phone's sheet comes in from the right in 260ms and leaves in 150ms. A row opens into its card in place (Unfold).
- List items, haptics and hover have no motion of their own, and nothing moves as decoration.

## Components

**Chat.** Phone bubbles have 24px corners, 16px by 10px padding and 17px/25px text. Mac bubbles have 14px corners, 13px by 8px padding and 15px/22px text. User messages sit right in the peach bubble. They read as written, except that lines beginning with `- `, `* ` or `1. ` are set in as a list and `<->` is one arrow. In the composer a line break goes on with the list, and one on an empty item ends it. The assistant's messages have no bubble: they are text on the page, starting at the left margin, 20px apart on the phone and 16px on the Mac. Two replies in a row stand 36px apart on the phone and 28px on the Mac, never with a line between them, and the gap grows in 260ms when a reply lands below. Files, code, tables and charts within them are white cards. Lifted by the long-press menu, a message gets a card of its own. The composer is a floating bar with 24px corners on the phone and 18px on the Mac, and the send button is always filled.

**Voice.** Where the hub has a key for speech recognition (Android and Mac), the round button is a microphone while the composer is empty and has no focus, and the send button as soon as there is text, an attachment or focus. While it is in use the field has its own line, the empty field says "듣고 있어요…", and the row below holds a wave, ✕ ("음성 입력 취소") and the send button, also with text or focus. The model chip makes room for the wave, and on a small screen the row is as high as on a large one. The wave (VoiceWave) shows how loud the microphone is, the newest at the right: ink bars that stay in place and rise with the sound, and a still row of muted dots in silence. With reduced motion the row stands still and fills up as far as the sound is loud. Send closes the microphone, waits for the last words with the spinner and "마저 듣고 보낼게요…" in the place of the wave, and sends once. When nothing was heard it sends nothing. ✕ works at any moment and puts back the text and the caret from before the first word. The send button shows the spinner while the microphone opens. Focusing the field at that time ends the voice input. The words appear in the field at the caret as they are spoken (inside a sentence without the full stop that the service adds at the end). Only a press on send sends them. Leaving the app or covering the composer closes the microphone and keeps the words, also when send was already pressed, and so does a lost connection or a limit. Leaving the room or editing the text ends the listening. There is no second microphone button. Without such a key the Android button for the phone's own speech recognizer stays beside the send button.

**Calls.** Where the hub offers voice calls, Android and the Mac show a round call button: on the phone at the right end of the top row, beside the badge of handed-over work (which goes narrow under 400px of width), on the Mac beside the button of the right panel. Every other platform and a hub without calls show no button. The call has the whole screen on the phone. On the Mac it takes the place of the conversation, the sidebar stays, and there is no speaker button. From top to bottom: the name and the time, the character, one line that says what the call does ("듣고 있어요", "생각하고 있어요", "말하고 있어요", "연결하고 있어요", "연결이 끊겨 다시 잇고 있어요"), the wave (ink while the owner speaks, the accent while the assistant does, three dots while waiting), the last words in 18px/28px, and round buttons with their names below. A button that is switched on has the ink fill. On a low screen the character stands beside the words. On the Mac the parts stay together within 620px of height. A call that fails says why, and offers "다시 걸기" or, without the microphone permission, "설정 열기". On the Mac a microphone or speaker that does not answer ends the attempt after 4 seconds at most.

The chat stays in reach during a call. "채팅 보기" or the back gesture leaves a green capsule (CallCapsule) right above the composer, with the time and a round button to hang up. The capsule opens the call again. The conversation keeps room for it, and the progress capsule stands above it, never over it. Voice input is off during a call. In the conversation, what was said looks like any other message with a small muted mark below it: "통화", or "통화 · 끊김" when the answer was interrupted and only the heard part is written. The start and the end of a call are muted lines in the middle, like a day.

While the assistant works the owner's phone during a call, a green capsule stands at the top of the screen over the other app: "모도리가 조작 중 · 멈추기". A touch on it or anywhere else stops the work, and the capsule goes.

Green (#37773F) means a call and nothing else: the capsules and "다시 걸기". Red (#C0453A) is the button that hangs up. Both are the same in light and dark, with white signs.

**Diagrams.** Boxes and arrows in one white card, laid out from top to bottom by the app. Boxes have the input fill, no outline and 12px corners, with the name in 14px and a muted note below it. Arrows and their words are muted. Boxes narrow before the card scrolls sideways, and text is never cut.

**Skills.** A slash that begins a word opens the list of skills above the composer, also within a sentence. It rises from the composer in 260ms and falls back in 150ms, and its upper edge follows the number of rows. A chosen skill stays `/name` in the text. A soft rounded shape is drawn behind it in the composer and in the bubble, only when the name is exactly in the list. The shape is painted and never replaces the text, so the caret, selection, composing and copying stay those of text.

**Photos.** Several photos are a small deck that opens in place to the width of the message. A press beside it folds it again, and whatever was pressed still does its own work. Scrolling, dragging and holding do not fold it, and the lines being read stay where they are. There is no button for it; screen readers get an action on the row of dots. The deck uses small thumbnails. An opened photo is decoded for the pixels it covers on the screen, never above the file, replaces its thumbnail without a flicker, and leaves memory when it folds (SharpPhoto).

**Opened files.** A photo, video, document or draft attachment that is open large closes with Escape, one layer at a time (EscapeCloses).

**Notices.** A short result appears in an opaque floating capsule 8px above the composer, or above the bottom edge where there is none (showNotice). It lies over sheets, never over the composer, and leaves after four seconds or when pulled down.

**Handed-over work.** It never stands in the conversation itself, nor in the progress capsule. Where a 352px panel fits beside a conversation of 560px, it floats at the right like the Mac sidebar, a tone darker than the page, and a "맡긴 일" button at the top right opens and closes it, with a dot in the needs-input colour (or, without that, the progress colour). The choice is remembered. On the Mac the panel under the assistant's face holds it wherever that fits (the conversation keeps 760px), and the button opens and closes that one; the 352px panel is for windows with less room. On a phone, or where the panel does not fit, a glass capsule at the top right shows a list icon and the counts of what needs the owner and what runs. It, or a swipe from the right edge, brings a 348px sheet with 28px corners over the dimmed conversation; its ✕, a press beside it, a swipe back, back or Escape put it away.

Inside, the same everywhere: chips by who has the work, in the words the hub gave (전체 first), then 확인 필요 (needs-input colour), 진행 중 (progress colour, waiting work included) and 완료 (done colour, folded). Each part has its coloured dot and its word. A row has the machine or the first letter of who has it, the title and one quiet line: place, who, how long ago, with "답 필요" at the right when the owner owes an answer. What could not be checked says "확인 못 함" and never looks like it is running. Pressed, the row opens into a white card in place: what is going on, the latest steps (a dot for the one going on, checks before it), the link, "자세히" for its own page and, for an answer, a filled "답하기". Below the face only three running rows show, with "N개 더 보기" for the rest. After the work come 다가오는 일정 (the nearest three) and 놓친 알림 (the newest five, chosen by the assistant), in quiet rows without cards or state colours; a row with a link opens it, and a part with nothing in it is not shown. What the assistant does itself, without handing it over, is only in its progress capsule: one line directly above the composer on every screen, also while older messages are read or the Mac panel is open. It never counts or names work that was handed over.

**Replies as they are written.** A reply stands in its final place from its first word and grows there. Before that, three small dots stand at the same place. No capsule says that a reply is being written. When it is whole, the message takes its place without a movement. Marks that are not closed yet are never seen. While older messages are read nothing is added below them until the reply is whole.

**Fields of the tasks.** The list ends with "작업 추가…" and an open task with "작업에 답하기", on every device: a floating pill (56px, 46px on the Mac) that grows to five lines, with the same filled send button and keys as the composer. What is written goes to the main chat, headed by the task's title and id. The field shows the spinner while it sends, empties only once the message is safe, and keeps its text when that fails or the page is left. A microphone shows only on Android, where it works.

**Answer buttons.** White floating capsules without an outline. The free-text answer beside them is a text button that opens a field in place.

**Input cards.** What the assistant asks for appears in the conversation as an A2UI surface built by the hub, never in a dialog. Several fields share one white card, at most 440px wide, with one filled button at the bottom. Choices are capsules, and a chosen one has the selected fill and a check. Fields the hub marks secret are hidden and always have a show/hide button. While sending, the fields are locked. After answering, the card lists the answers and only says that a secret was entered. A2UI inside message text only shows: its fields are locked and its buttons do nothing.

**On the desktop.** On the Mac the owner can let the assistant out of the app, off by default. There is always exactly one: while it is out, no face stands in the app, the toolbar has the name instead, and only the preview for choosing a character stays. It is soft rice cake, but calm: a walk rocks it a little, it stretches some before it comes off, gives once when let go and is round again about a second after a high fall, always with its feet on the ground and its face readable. It comes in five sizes, from 50% to 150%; the words in its bubble stay between 11 and 13 points, and wrap after about 15 letters. What moves is drawn with every beat of the screen, 60 a second, and its breath at rest 30, from one round of pictures that is drawn once and shown again. Its bubble is white in both modes, holds at most 60 letters and leaves after seven seconds. Clicks beside the body go to what is behind it. With reduced motion it stands where it was put.

**Sidebar.** On the Mac it is a floating panel 8px from the window's edges. On the phone and the Fold it is a flat column a tone darker than the page. One menu button opens and closes it, at the top left of the screen beside it, which is where it stays whether the sidebar is shown or not: a round ☰ on the phone and the Fold, and the sidebar icon on the Mac, which steps right of the window buttons only while the sidebar is hidden. The sidebar itself has no menu button. The phone's drawer, which covers the screen, closes with its ✕, a tap beside it, a swipe or back. The selected row has the selected fill and an accent icon. Right after installation it holds only the conversation. The word 채널 comes with the first channel. 약속과 할 일 and 나에 대해 아는 것 are in the settings, once they have something in them. Schedules, watchers and notes have no page: people ask for them in the conversation. Below the chat there is one channel list. Tasks and alerts are rows in it, first until someone moves them, and have no button elsewhere. Every row has the same menu: look, order, turn off, delete. The round button beside the word 채널 opens the full list, which has a switch per row and the deleted channels at the bottom. The look editor shows the provided icons, then 내 아이콘 in the same grid: what the owner uploaded and the assistant drew. A long press, or a right click on the Mac, deletes one after a question that names the channels showing it. A drawing in one colour takes the text colour like a symbol. The app never says 확장 or asks people to manage channels in settings.

**Buttons at the end of the sidebar.** 설정 is always there and is the only one after installation. Up to five more follow, chosen by telling the assistant: 허브 상태, AI 남은 사용량, 약속과 할 일, 나에 대해 아는 것 or a screen the assistant made. They stand side by side as plain icons on the Mac and as 52px round buttons elsewhere; in a short window they are at the top. Every one opens over the conversation and never replaces it: a sheet from the bottom, a 620px dialog on the Mac. Pages opened inside stay in the same sheet. A screen that has a button is not in the channel list too. An accent dot on 허브 상태, or on 설정 without that button, means a new hub version. 허브 상태 and AI 남은 사용량 open a sheet as tall as its content (a 440px dialog on the Mac) with white cards: engine and model, the hub's version, and the computer's CPU, memory, disk, temperature and uptime, read again every five seconds while open. A bar turns to the danger colour from 90%.

**Settings.** Only what people look for or cannot say to the assistant has a row: the assistant, screen mode, text size, notifications, the hub, and the app. Matters of taste, such as accent, haptics and motion, are changed by telling the assistant, and one line under the group says so. There is no search field; a list that needs one is too long. Rows sit in white grouped cards on the sheet, divided by faint lines that start at the label. The last row has none.

**Dialog.** Use ModoriDialog in app/lib/core/ui/dialog.dart. A left-aligned title (20/600 phone, 17/600 Mac) precedes optional description, content and buttons. The title and content scroll together. Keep actions visible at 130% text size. No decorative icon unless it carries meaning.

**Dialog buttons.** The main action is a filled ink button and cancel is a quiet text button beside it. Destructive actions use the danger color and name the action, such as "삭제". Never show two filled buttons together.

**Input.** Use LabeledInput for a visible label above a filled field without an underline. A single note can use the dialog title as its label. Minimum field height is 48px on phone and 36px on Mac. Show the counter from 90% of the existing limit. Keep focus outlines. Password fields have a show/hide button inside the right edge. Errors appear as short text below the field with a danger border.

**Busy state.** The main button keeps its width and shows a small spinner while fields are locked.

## Do's and Don'ts

- Do keep one clear main action per dialog.
- Use action verbs such as "저장", "삭제" and "로그인".
- Don't use decorative gradients, neon colors or stock illustrations. Glass and edge fades come only from the shared surfaces.
- Don't replace a removed border with a grey fill.
- Don't rely on placeholder text as the only label.
- Don't introduce colors outside these tokens. In particular, dialogs and menus must not use the generated pink Material surface (#F7E4DF).
