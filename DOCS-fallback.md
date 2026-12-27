# The phone helps you when the PC fails

On a phone with `claude-phone`, the app still gets you text.
You find this code in `lib/assist/fallback_assistant.dart`.

## The app asks three in turn

1. The app asks the PC.
2. Then it asks Claude on the phone.
3. Then it asks the small model on the phone.

You get this help for `explain` only, not for voice clips.
The app runs each ask in one place only.
Without `claude-phone`, the app asks the PC as it did before.

## The phone takes these steps

- When the PC is not up, the phone asks `claude-phone` at once.
- When no PC claims the request in `10 s`, the phone takes it back.
- It can do that only while no PC holds the claim.
- When the phone finds no request, the send may still reach the PC.
- So the phone puts a bar in `results/{rid}`.
- The PC skips each request that has a row there.
- If a PC holds the claim, the phone lets it run.
- The phone also lets an old PC run its job.
- When the PC gives back a fault, the phone asks `claude-phone`.
- The phone keeps the text on the net till it saves the note.

## The PC takes these steps

- The PC sends `version` `2` with its live sign.
- It writes `claimed` with `if-match` before it runs a request.
- The PC fails that write when you took the request back.
- A crash can stop a claimed run.
- The PC then says `przerwane na PC` and does not run it once more.

## The app keeps these things

- `sent/<id>` says where the app sent each ask.
- It also holds the text from the phone till the note is safe.
- The app reads the same request when you start it once more.
- A note holds `by` with `phoneClaude` or `phoneModel`.
- The app marks the small model as less sure.
- A note from the PC has no `by`.

## The app keeps one ask per text

- When you ask again, the app runs the same ask.
- The app keeps your ask when the PC says no word.
- It drops it when the PC gave a fault and the phone fails.
- The app keeps it while the phone may still run it.
- The app keeps each send mark `put` in `sent/<id>`.
- With that mark, the app tells you the PC lost its text.
- The app does not run that ask once more.
- After `30 min`, the app stops the old phone run.
- Then it asks the PC first again.
- When the stop fails, the app asks the phone again.

## Both sides use one prompt

The phone fills the same prompt as the PC.
You find it in `lib/assist/explain_prompt.dart`.
You run `test/site/explain_prompt_test.dart` to check that they match.

## When you ship it

You must ship the PC code before you ship the app.
The app does not take a request back from an old PC.
