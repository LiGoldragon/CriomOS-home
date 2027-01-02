# Listener 5.3.5 in Home: qualification, his history, and return

The Home pins the public Listener release and both contracts through the
same source. This adds no menu. A published Home does not itself switch
the machine: Operation fits the matched generation from CriomOS and
changes it only after the Listener is idle and its state has been copied.

## The match

One revision supplies the Nexus, Translator, ordinary and meta clients,
paste program and words. Home leaves the four Niri bindings, notification
environment, gopass entry names and desktop paste chords in place. The bar
reads the same status and level streams through the new ordinary client.
The v5 clients use sockets beside the Matrix; the old clients use the old
runtime sockets. **The keys of this Home do not reach an older Listener
that still runs**, and say nothing of it: the new Listener starts together
with the Home.

The words are those of the pinned revision and have their own config
filename. A Translator does not start with the words of another version.
The two daemons must **never** open the same Matrix concurrently.

The unit is still `listener.service`, gated on Edge/Min and ordered
after the graphical session and audio. The launcher tunes the Translator
with the generation's absolute paste, copy, notify and key programs before
starting the Nexus, and ends both when one ends. It creates only when the
Matrix path is absent. A truncated store gives a visible notification and
exits 78 without binding the Nexus sockets; the unit will not restart
automatically on that exit.

The initial settings are only for a new Matrix. An existing Matrix, of
Listener 1.6.0 or 1.9.0, upgrades on open and retains its own settings
where supported: what is new in them starts at the Listener's own values.
Old Gemini entries, dangling order names and obsolete settings do not carry
forward. Retained backend order, kept text, audio references and recorded
failed attempts do. The upgrade does not rewrite audio.

## Two settings, on his word

The initial settings of a new Matrix name `openai-file` after
`realtime-gpt-transcribe`, so that a broken answer has a next service to go
to. If the recording file stops growing for 60 seconds instead of 5,
live transcription ends. Once recording finishes, the same service
transcribes the whole file. The first service's response timeout remains
180 seconds.

Existing stores keep their settings unless explicitly changed.

```sh
listener-meta 'Configure.Order.[ realtime-gpt-transcribe openai-file ]'
listener-meta Configure.Stall.60
```

Each answers `Configured`. `listener-meta Configuration` shows them, and the
same commands with the earlier values take them back.

## His history first

The new Listener changes the store at its first open, and an older one
cannot open it after that. So, when he has ended his recording and its text
has come:

```sh
systemctl --user stop listener.service
cp -a ~/.local/state/nexus/listener ~/.local/state/nexus/listener-before-5.3.5
diff -r ~/.local/state/nexus/listener ~/.local/state/nexus/listener-before-5.3.5
```

The copy holds the Matrix and all its audio. Keep it private, and keep the
Home it belongs to rooted. Then this Home, either as part of the system of
the next start, or live and at once followed by

```sh
systemctl --user start listener.service
```

A refusal is not an invitation to create an empty store. Keep the damaged
file separately if a restore is needed.

## Return

```sh
systemctl --user stop listener.service
mv ~/.local/state/nexus/listener ~/.local/state/nexus/listener-5.3.5
cp -a ~/.local/state/nexus/listener-before-5.3.5 ~/.local/state/nexus/listener
```

Then the Home from before, with its clients, words and programs, and its
`listener.service`. The old Listener sees the history at the copy. It
cannot open the upgraded Matrix or merge its later history; that history
and its audio remain in `listener-5.3.5`.
