# Wheelie World (bikeroblox)

An original Roblox bike game in the spirit of open-world wheelie games like Project Wheelie.
All code and visuals are generated from scratch using Roblox primitives - no copied assets.

## Features

- Rideable bike with throttle, reverse, braking and speed-sensitive steering
- Wheelie physics: hold a wheelie, find the balance point, build a combo - or loop out
- Backflips: hold the wheelie key while airborne, land near level to stick the landing
- Stunt scoring: wheelie combos, big air and backflips with on-screen popups
- Procedurally built map: asphalt ground, four ramps, a cone ring and boundary walls
- Bike model (frame, tank, seat, handlebar, spinning wheels) generated in code
- Crash, wreck and instant respawn flow

## Files

```
src/server/GameManager.server.lua   - map, bike physics, scoring, remotes (server Script)
src/client/BikeController.client.lua - input, follow camera, HUD (LocalScript)
```

## Setup in Roblox Studio

1. Open Roblox Studio and create a new place (or open an existing game).
2. Create a **Script** inside `ServerScriptService` named `GameManager` and paste in
   `src/server/GameManager.server.lua`.
3. Create a **LocalScript** inside `StarterPlayer > StarterPlayerScripts` named
   `BikeController` and paste in `src/client/BikeController.client.lua`.
4. Press Play (F5). The map, bike and HUD are created automatically at runtime -
   no manual model building needed. The default character is hidden while riding.
5. To publish, use File > Publish to Roblox As and choose your group/place.

## Controls

| Input | Action |
| --- | --- |
| W / Up | Throttle |
| S / Down | Brake, then reverse |
| A / D or Left / Right | Steer |
| Space (hold) | Wheelie; in the air, backflip |
| Shift | Brake |
| R | Respawn |

## Tuning

Handling constants (top of `GameManager.server.lua`): top speed, acceleration,
turn rate, wheelie lift/fall strength, balance and crash angles.

## Notes

- Physics is server-authoritative arcade handling: planar velocity and orientation are
  driven in `RunService.Stepped`, vertical motion stays physical so ramps launch you.
- Keyboard/mouse controls are implemented; mobile touch buttons are not included.
