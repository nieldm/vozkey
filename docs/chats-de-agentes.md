# Chats de Agentes

Decided with the user on 2026-12-28 (grilling, by voice). Every Llamada with an Agente of hc is kept as a chat on the phone, so a Llamada can be hung up and called again with the conversation still there, and what the Agente says while nobody is on the line lands in its chat with a mark of news.

## Decisions

1. **One chat per Agente.** It continues in every Llamada; each Llamada starts with a separator line («Llamada · 28 dic 10:15»). The Llamada with VozKey (the Ayudante) stays out.
2. **Messages after hanging up.** While the app is active, hanging up keeps following the Agente silently: its answers (the same `sayNewAnswers` logic: finished answers while working, all once it stops) go to its chat, not read aloud. When the app comes back from the background, each Agente with a chat is caught up by reading its terminal screen (`terminal.read`, `readLines`) and adding the answers not yet in the chat. No push notifications with the app closed.
3. **Entry point.** A toolbar button «Llamadas» (bubbles symbol, `chatsButton`) on the main screen, always shown (decision 13: VozKey needs no hc). It carries a dot when any chat has news.
4. **Opening a chat** shows it to read, without calling: the whole conversation, a «Llamar» button and a text field with send, like Mensajes. Opening a chat (or being in a Llamada with it) marks it seen.
5. **Writing without calling.** What is typed is sent to the Agente (`terminal.send`) and kept in the chat; its answers arrive silently.
6. **News.** A chat has news when the Agente left a message not seen since the chat was last open or in a Llamada. When the Agente is blocked or in error, the dot is orange («needs you»). Working, or idle without saying anything, is no news.
7. **Resuming.** An Agente made by VozKey gets a Claude Code session id when hired (`claude --session-id <uuid>`), kept in its chat with its machine, folder and name. «Llamar» on a finished Agente (button or «llamar a <nombre>») opens a new terminal on the same machine and folder with the same name, running `claude --resume <uuid>`, shows «Retomando…», and starts the Llamada once it is live, in the same chat. Finished Agentes not made by VozKey are read only.
8. **The list** has two groups: «Conversaciones» (Agentes with messages, live or finished, by last activity) and «Sin llamar» (live Agentes with no messages, newest first). A row shows the name, the state, the last message, the time since the last activity Twitter style («ahora», «5 min», «2 h», «3 d», after a week «21 dic»; for «Sin llamar» since it was created), and under the name the machine and the folder («occulus · ~/Projects/vozkey»: home shortened to ~, a long path cut at the start so the project shows). Calling or writing to one in «Sin llamar» moves it to «Conversaciones».
9. **Deleting.** Only by hand: swipe a row, or «Borrar conversaciones» in Ajustes → Almacenamiento (with its size and count, confirmed like «Borrar historial»). Deleting the chat of a live Agente clears its messages and it goes back to «Sin llamar».
10. **Storage.** Only on the phone, whole answers (not just the summary), the last 1000 messages per chat, outside the `.vozkey` backup.
11. **«dile a <nombre> …»** from the main screen also goes into that Agente's chat, and its answers arrive there silently. The spoken notices (done, blocked) stay as today and also light the dot.
12. **Wide screens** (iPad, iPhone Duo open; decided by `ScreenLayout`, not the device): the list on the left, the chosen chat on the right. On a narrow screen the chat pushes over the list.

## Identity of a chat

A chat is keyed by its own id, not by the terminal address: a resumed Agente gets a new address. It records the current address, the machine (nil for the core), the folder, the spoken name and the session id when VozKey made it. A live terminal maps to the chat whose address it has; a resumed one takes over the chat it resumed.

## The chat with VozKey (added 2026-12-28)

Decision 1 left the Ayudante out; the user then asked to bring it in:

13. **VozKey is a chat too**, pinned at the top of «Llamadas» above «Conversaciones», always there even with no messages. The main screen's «Llamar a VozKey» button goes away. Since VozKey needs no hc, the «Llamadas» button is always shown. «VozKey, …» still opens its Llamada, and everything said there is kept in its chat, with a separator per Llamada.
14. **Memory stays short.** The chat is kept and shown whole, but the Ayudante answers with only the last minutes, as `AyudanteMemory` does today: the phone's model has little context, and each Llamada starts clean.
15. **Writing to VozKey without calling**: it answers in the chat without voice and does what is asked with its Herramientas; when it asks to confirm, the Ejecutar / Cancelar card shows in the chat.
16. Its row reads «Ayudante · en este iPhone». Swiping it clears its messages (it stays on top); «Borrar conversaciones» clears it too.

## Hiring from «Llamadas» (added 2026-12-30)

17. **«Contratar agente» moves into «Llamadas».** The main screen's button (`hireButton`) goes to the toolbar of «Llamadas», shown while hc is connected; «Nuevo agente» in the hc plugin's settings and «contratar agente …» by voice stay. «Crear» there opens the new Agente's chat (beside the list on a wide screen) and its Llamada starts over it, as «Llamar» does: hanging up leaves its chat.

## Photos and files (added 2026-12-31)

17. **A clip beside the field** of an Agente's chat offers «Fotos» (up to 5 from the library) and «Archivo» (from Archivos). What is picked shows above the field and can be taken out; VozKey's chat has no clip.
18. **They go beside the terminal**, on the Agente's machine, with `terminal.put` (hc puts them in a folder of the terminal, removed with it), and their paths go after the text in the message, so the Agente opens them. A photo goes as a JPEG of at most 2048 px; anything past 8 MB is refused before sending.
19. **The chat keeps** the text as written and each attachment's name, path and, for an image, a small thumbnail. In a Llamada the message with the paths is said there.

## Despedir (added 2027-01-01)

Asked by the user by voice: an Agente can be fired, and its conversation goes with it.

20. **«Despedir»** is in a row's swipe, beside «Borrar» (not the full swipe), and in the «Más» menu of its chat beside «Llamar». It asks first, with the Agente's name: nothing comes back.
21. **What it does**: a live Agente's program ends on its machine (`terminal.kill`) and its terminal goes (`terminal.rm`); a finished one only has its terminal removed if hc still lists it. Its chat is deleted with its session id, so it cannot be resumed. A Llamada with it hangs up first, without saying it finished.
22. **If hc cannot end it** (no connection, machine down), an alert says so and the Agente and its chat stay. «Borrar» keeps working as in decision 9: only the messages.

