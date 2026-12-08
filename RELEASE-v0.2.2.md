# v0.2.2 (draft, not published)

Fixes boss fights starting twice or again after you won them (GitHub issues #1 and #2).

- **K. Round (Chapter 1) only happens once.** A player who was pulled into the fight kept playing
  their own copy of the K. Round scene in the background, which started a second K. Round on top
  of the first (two K. Rounds on screen, then a crash or a softlock). Their copy is now removed when
  they join the fight. Knocking off the crown ends the fight normally for everyone.
- **Boss fights no longer restart after you win them.** A boss's "fight is over" state is only saved
  at the end of the scene after the fight, in the game of the player who started it. Until then the
  other players' games could start the whole scene and the fight again (for example when their room
  was rebuilt after the battle, or when they walked back in), and pull everyone into it again, two or
  three times. Every story battle is now shared between the players: once it is won it is not
  started again anywhere, and nobody is pulled into a repeat.
- **After a boss fight you were pulled into**, you watch the scene that follows (the other player's
  dialogue is shown) and are moved to where it ends, the same as after a shared cutscene.
- **Susie vs Lancer (Chapter 1 castle prison)** no longer crashes or traps the players who were
  pulled in. That fight is ended by its scene rather than by winning, so a pulled player's battle
  never ended; now it ends when the other player's does.
- This works for every boss and story battle in Chapters 1-5, whatever starts it.

Everyone must update: v0.2.2 can't play with older versions (protocol version 4).

If a save is already past a broken boss fight, nothing needs to be done. If a fight is stuck, the
F9 softlock tools still work ("replay this room's story" replays the scene and the fight once).

Includes everything from v0.2.1. Written almost entirely by AI (Claude, via Claude Code), directed and
tested by a human. Online (network) co-op; no DELTARUNE game files included.
