# Toaplan V1 for Analogue Pocket

This is my Analogue Pocket core for Toaplan's V1 arcade hardware. This core plays the eight games made for that board, each as its own entry in the Pocket library:

- **Truxton / Tatsujin**
- **Out Zone**
- **Hellfire (2P)**, with Hellfire (1P, Checkpoints) in Alternatives
- **Fire Shark (2P)**, with Same! Same! Same! (2P), Same! Same! Same! (1P, Checkpoints) and the two Korean versions in Alternatives
- **Zero Wing (2P)**, with Zero Wing (1P, Checkpoints) in Alternatives
- **Demon's World (Set 1, Western route)**, with Set 2 (Western route) and Sets 3 to 5 (Eastern route) in Alternatives
- **Vimana (World)**, with Vimana (JP) in Alternatives
- **Rally Bike / Dash Yarou**

## Installing

Unzip the release at the root of your Pocket SD card. No ROMs are included. Your `.rom` files go in `Assets/toaplan1/common/`; the MRA files are next to the game entries in `Assets/toaplan1/syltendo.Toaplan V1/` (and its `_alternatives/` folder) if you need to build a ROM from your own MAME set. A README in `Assets/toaplan1/common/` lists the expected file names and sizes.

The platform image is by **dyreschlock**, used with his permission and credited to him. Thank you!

If you are updating from v0.1.0, three ROMs are new: `rallybik.rom`, `outzoneh.rom` and `hellfire1.rom`. Please also check each game's settings once after updating: several lists were renamed or reordered since v0.1.0, so a saved choice may not point where you expect.

## Controls

Coin is on Select and Start is on Start in every game.

| Game | B | A | X |
| --- | --- | --- | --- |
| Truxton / Tatsujin | Shot | Bomb | Pause |
| Out Zone | Shot | Bomb | |
| Hellfire | Shot | Shot Direction | Pause |
| Fire Shark and alternatives | Shot | Bomb | Pause |
| Zero Wing (both versions) | Shot | Beam/Bomb | Pause |
| Demon's World and sets | Shot | Jump | Rapid Shot |
| Vimana (World) and Vimana (JP) | Shot | Bomb | Rapid Shot |
| Rally Bike / Dash Yarou | Accelerator | Brake | |

## Settings

Each game has its own settings menu with the arcade DIP switches, named in plain words: Coinage where the two coin slots share one price table (one setting drives both slots at the same price step; the games with separate A/B coin pricing keep their factory setting), Difficulty (Easy / Normal (default) / Hard / Very Hard), lives, bonus life, Region, demo sounds and service mode where the board has them. Fire Shark's **Region Notice** is off by default, so there is no region warning screen unless you turn it back on. The vertical games (Truxton, Out Zone, Fire Shark and its alternatives, Vimana and Rally Bike) also have **Orientation**: 0° (the default, upright on the Pocket screen), 90° CW, 90° CCW and 180°, for docked play on a physically rotated screen. There is no separate handheld/docked profile, so remember to set Orientation back to 0° afterwards.

A few additions of mine, all off by default:

- **Turbo Shot** (Out Zone, Hellfire, Zero Wing): holding Shot pulses it about 11.5 times a second. The second button is never pulsed.
- **Turbo Shot (smart)** (Truxton, Fire Shark and alternatives): same idea, but the pulsing suspends itself while a weapon needs Shot held steady — Truxton's blue homing weapon and Fire Shark's red flamethrower — and resumes with the other weapons.
- **Start Stage** and **Start Loop** (Truxton, Hellfire, Out Zone, Zero Wing (both versions), Fire Shark and its Same! Same! Same! and Korea alternatives, Vimana (World) and Vimana (JP); Demon's World and its sets have Start Stage only, since the game has no loop counter): start at any stage — Truxton's five (1 Blue, Yellow, Red; 2 Orchid and Purple; 3 Poison Asteroid; 4 Galaxy Pool; 5 Magman Asteroid), Hellfire's six (1 Hoggr; 2 Qat; 3 Syrinx; 4 Lodur; 5 Urd; 6 Pholus), Out Zone's seven (plain numbers; the game has no stage names), Zero Wing's eight (1 Natols; 2 Legrous; 3 Pleades; 4 Aquese; 5 Submarine Tunnel; 6 Barricade Zone; 7 Bellon; 8 Gerbarra), Fire Shark's ten (1 Operation A through 10 Operation J), Vimana's six (plain numbers) or Demon's World's ten (plain numbers) — and loops 1 to 3 where the game loops, at the difficulty a played-through game would have reached. These settings are not saved: every launch starts at Stage 1, Loop 1 unless you change them again. Changing them reboots the game to its original warning and title screens; insert a credit and press Start as usual, and the game begins at the chosen stage and loop.
- **Weapon Select** (Truxton, Fire Shark and alternatives): Original (the default, nothing changes), then the three weapons by colour — Truxton: Red - Power Shot, Green - Truxton Beam, Blue - Thunder Laser; Fire Shark: Blue - Spread Shot, Green - Beam, Red - Fire. Choosing a colour switches your weapon immediately in game, exactly like picking up a capsule, so your power level is kept (on Fire Shark both players switch); Capsules still work normally during a life. After a death you return with the base weapon, as on the arcade board, even though the menu still shows your choice. This setting is not saved: every launch starts on Original unless you change it again.
- **Invincibility** (every game except Truxton, the Fire Shark family, Zero Wing and Hellfire): the board's no-death debug switch, under one clear name.
- **Hitbox** (Truxton, Hellfire, Fire Shark and its Same! Same! Same! and Korea alternatives, and Zero Wing): Normal (the default), Small or Invincible. Small shrinks the ship's collision window from the next life on — Truxton 22x23 to 10x11 pixels, Hellfire 24x12 to 12x6, Fire Shark and Korea harder 24x16 to 12x8, Same! Same! Same! and Korea easier 24x12 to 12x6, Zero Wing 16x10 to 8x5 — with capsule pickup kept at its original window; Invincible is the no-death debug switch.
- **Speed Down / Speed Up** (Truxton, Hellfire, Zero Wing, Fire Shark and alternatives): during play, **L** steps your movement speed down and **R** steps it up between Original, +25% and +50%, applied live to your current speed, speed capsules included, for both players. Every launch starts at Original; there is no menu setting. Capsules still speed you up step by step and death still resets them. The picture brightens in one pulse for Original, two pulses for +25% and three for +50%. Out Zone, Vimana, Demon's World and Rally Bike have no such control.
- **Auto Bomb** (Truxton, Fire Shark, Out Zone and Vimana, alternatives included): a hit that would kill you fires a bomb from your stock instead, with a short grace window so the next bullet cannot finish you before the bomb clears the screen. With no bombs left, or while Invincibility (Truxton/Fire Shark/Zero Wing/Hellfire: Hitbox on Invincible) is on, nothing changes. On Truxton, Fire Shark and Out Zone it shares the **Weapon Assist** setting with Turbo Shot (Off, Turbo Shot, Auto Bomb, or Both); Vimana keeps a plain Auto Bomb toggle.
- **Disable Red Flash** (Zero Wing (both versions)): removes the one-frame solid red flash the arcade game shows on every kill.
- **2P Controls** (Rally Bike): Shared (the default) or Dual. Rally Bike's two players take turns; on Shared, the first controller drives both turns, and on Dual each docked controller drives only its own player. Coin and Start work on either controller in both modes.

Demon's World and Vimana have no Turbo Shot setting: Demon's World already had a native Rapid Shot button on the PCB, and in Vimana Shot is tap for the twin shot or hold to charge, so rapid fire is the separate X button in both games. Rally Bike has no Turbo Shot either: Accelerator and Brake are held buttons.

In Truxton, Hellfire, Zero Wing and Fire Shark (where L/R step the speed), pressing **X** pauses; in the other games, pressing **R** pauses. The picture freezes, slightly dimmed, and the sound stops; pressing the same button again resumes. Either player's pause button works when docked. The game also pauses while the Pocket menu is open, on a plain black background, and resumes when you close it.

## Known limits

I tested the games on my own Pocket, but Rally Bike docked two-player is not tested yet, and not every alternative, region and setting through a full playthrough. Weapon Select switches your weapon immediately, but after a death you return with the base weapon, as on the arcade board, even though the menu still shows your choice. I can't guarantee everything works perfectly through every game.

## Credits and licence

The core itself is not mine: it's a Pocket port of Erin Olafson's (va7deo) MiSTer Toaplan V1 core, [zerowing](https://github.com/va7deo/zerowing), built on Jotego's jtframe framework for the Pocket side. The platform image is by dyreschlock, used with his permission and credited to him. I'm not a developer. AI tools took charge of the technical side, and I did the hardware testing and the choices.

This project is free software under the GNU General Public License, version 3 or later; see [LICENSE](LICENSE) and [NOTICE](NOTICE) for the third-party components and their licences. The platform image is not covered by that licence. No game ROMs are included.

## Source layout

- `src/orig/` — working copy of the upstream MiSTer core used as the parity reference.
- `src/shared/` — sources shared by the reference and Pocket builds.
- `src/extract/` — the extracted Toaplan V1 game logic used by the Pocket core.
- `hdl/` — the Analogue Pocket top level and the additions described above.
- `pocket/` — jtframe Pocket framework sources and `package.py`, which assembles the release zip without ROMs.
- `sim/` — simulation benches. See [SIM.md](SIM.md) for the bench architecture and commands.
