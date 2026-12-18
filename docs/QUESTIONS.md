# Questions for you

Most important first. Write your answer after **Your answer:**, or just tell Claude Code in the chat ("1: yes, 3: b").
If a question isn't blocking, work carries on with the default until you answer.

Last updated: 18 December 2026

| # | Question | Blocking progress? | Needed by |
|---|---|---|---|
| 1 | Fix the signing certificate | **Yes, for running on the iPad.** Not for building | Task 13 |
| 2 | Are automatic iPadOS updates off? | **Not now, but iPadOS 27 would block all iPad testing** | Now |
| 3 | What can you plug into the iPad to listen? | **Yes, for two iPad checks.** Not for building | Task 13 |
| 4 | Is your Apple developer account free or paid? | No | Task 13 |
| 5 | Should the tempo trainer finish exactly on the target? | No | Task 12 |
| 6 | What happens when the headphones are unplugged? | No | Task 13 |
| 7 | What happens when you delete the box that's playing? | No | Task 12 |
| 8 | Is "Drum Circle" the final name? | No | Task 13 |
| 9 | Do you have drum samples to use? | No | Task 14 |
| 10 | How do the presets sound to you? | No | After Task 13 |
| 11 | Should count-in clicks go out over MIDI? | No | Task 24 |
| 12 | GarageBand or Logic? | No | Task 21a |
| 13 | Do you want Ableton Link or a real iPhone test? | No | Session 5 |

## 1. Fix the signing certificate
**Blocking progress?** Yes, for running on the iPad (Task 13). Building and the simulator carry on without it.

Your certificate is on this Mac, but macOS lists it as not valid for signing. The likely cause is that Apple's linking
certificate, "Worldwide Developer Relations G3", isn't in your keychain; only an old one that expired in 2023 is there.

- **a)** Claude Code downloads the G3 certificate from apple.com and adds it to your login keychain.
- **b)** You do it: download "Worldwide Developer Relations - G3" from apple.com/certificateauthority and double-click it.

**Default:** none. This needs your OK.

**Your answer:** done.

## 2. Are automatic iPadOS updates off?
**Blocking progress?** Not now. But iPadOS 27 needs Xcode 27, which can't run on this Mac, so an update would end testing
on the iPad.

Your iPad is on iPadOS 26.3.1, which works. Check Settings → General → Software Update → Automatic Updates.

**Your answer:** done.

## 3. What can you plug into the iPad to listen?
**Blocking progress?** Yes, for two checks: unplugging headphones while a beat plays (Task 13), and setting the tap-pad
timing (Task 20). Building carries on.

The iPad Air (4th generation) has no headphone jack. You need USB-C headphones, a USB-C to 3.5 mm adapter or a USB audio
interface. Bluetooth is too delayed to judge tap timing, but AirPods are useful as a second test.

**Your answer:** i'll use it's speaker, or bluetooth (understanding it cannot work with tapping)

## 4. Is your Apple developer account free or paid?
**Blocking progress?** No.

With a free account, the app stops opening after 7 days and has to be reinstalled from Xcode. Paid is only required for
question 13.

**Default:** assume it's free.

**Your answer:** free.

## 5. Should the tempo trainer finish exactly on the target?
**Blocking progress?** No.

Going from 100 to 110 BPM in steps of 3 currently stops at 109.

- **a)** Make the last step shorter, so it lands on 110.
- **b)** Keep every step equal and stop at 109.

**Default:** a, which is closest to your design doc.

**Your answer:** a

## 6. What happens when the headphones are unplugged?
**Blocking progress?** No.

The plan says the beat keeps playing, restarting from the beginning of the current box. Most music apps pause instead.

- **a)** Keep playing through the speaker, with no count-in.
- **b)** Stop.

**Default:** a, as in the plan.

**Your answer:** pause

## 7. What happens when you delete the box that's playing?
**Blocking progress?** No.

- **a)** Its bar plays to the end, then the next box starts.
- **b)** It goes silent straight away until the next bar line.

**Default:** a.

**Your answer:** a

## 8. Is "Drum Circle" the final name?
**Blocking progress?** No.

The app's ID is now `com.GalAshk.DrumCircle`. You can change the displayed name at any time. Changing the ID later makes
it a separate app on the iPad, without your saved songs.

**Default:** keep both.

**Your answer:** chnage to "Rythmicle"

## 9. Do you have drum samples to use?
**Blocking progress?** No.

The app generates its own "Synth" kit, and you can import real kits. A folder of samples you actually use would make the
import tests realistic. If so, where is it?

**Default:** test with generated files.

**Your answer:** i do! in /Users/mymac/Music/Ableton/DNB_orginized - but it's mostly for dnb.

## 10. How do the presets sound to you?
**Blocking progress?** No. You can answer once there's sound.

Your pictures didn't show these, so they were chosen for you:

- **UK garage:** 130 BPM and a dark green background.
- **Rumba clave:** the two extra shapes play rim and low tom, quieter than the clave.

**Default:** keep them.

**Your answer:** ok

## 11. Should count-in clicks go out over MIDI?
**Blocking progress?** No.

If they do, a connected instrument plays the clicks as notes.

**Default:** no, you only hear them from the app.

**Your answer:** no

## 12. GarageBand or Logic?
**Blocking progress?** No.

Which one do you use on the Mac? It's for checking MIDI and exported files.

**Default:** GarageBand.

**Your answer:** 

## 13. Do you want Ableton Link or a real iPhone test?
**Blocking progress?** No.

Both are optional.

- **Ableton Link** needs the paid Apple Developer Program and Apple's approval.
- **A real iPhone test** needs TestFlight, which also needs the paid program, or a newer Mac to install from.

**Default:** skip both. The iPhone layout is checked in the simulator only.

**Your answer:** skip.
