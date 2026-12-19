# Godot 4 Implementation Plan: Co-op Pod-Racer Pit Crew

**Target Engine:** Godot 4.8-stable (Jolt Physics enabled)  
**Genre:** 1–4 Player First-Person Physics Co-op  

---

## Project Setup & Architecture Standards
* **Physics Engine:** Jolt Physics (default in Godot 4.8) for reliable rigid-body stacking, throwing, and joint constraints.
* **Authority Model (Hybrid):**
  * **Client-Authoritative Movement:** Each player owns their own `CharacterBody3D` (`set_multiplayer_authority(peer_id)`) for zero-latency walking, jumping, and mouse-look.
  * **Server-Authoritative World & Physics:** The Host (peer `1`) owns the Pit Bay state, the Pod Racer state machine, timers, and all loose `RigidBody3D` tools/parts. Clients send lightweight `@rpc("any_peer")` requests to pick up, drop, throw, or use tools.
* **Folder Structure:**
  * `res://autoloads/` — `NetworkManager.gd`, `GameEvents.gd`, `PlayerProgression.gd`
  * `res://scenes/main/` — `Main.tscn` (Lobby UI + World container)
  * `res://scenes/player/` — `DroidPlayer.tscn` (First-person rig + hands)
  * `res://scenes/pod/` — `PodRacer.tscn` + modular fault zones
  * `res://scenes/props/` — Wrench, Extinguisher, Welder, Turbine, Energy Binder, Coolant canister, Nose cone, Radiator scraper, Dirty/Clean Shop Rags
  * `res://scenes/shop/` — `GarageShopTerminal.tscn` + UI overlay
  * `res://assets/` — Models, textures, spatial SFX

---

## Phase 1: Multiplayer Foundation & First-Person Droid Rig
**Goal:** Two or more instances connect locally, walk around a graybox garage, see each other's droid bodies, and physically collide.

1. **Autoload Network Manager (`NetworkManager.gd`):**
   * Implement `ENetMultiplayerPeer` host (`create_server`) and join (`create_client`) functions.
   * Add command-line argument support (`--host` and `--join`) so 2–4 instances can be tested simultaneously from **Debug → Customize Run Instances**.
2. **Player Spawning & Sync (`DroidPlayer.tscn`):**
   * Use a `MultiplayerSpawner` in the main level scene to instantiate player nodes named deterministically after their `peer_id`.
   * Build the first-person rig: `CharacterBody3D` → `Head (Node3D)` → `Camera3D` + `RayCast3D` (interaction reach) + `Marker3D` (`HoldPoint`).
   * Attach a separate third-person visual mesh (colored droid chassis + visor) hidden from the local camera (`VisualInstance3D` layers) so players see their own hands/tools while seeing full droid avatars for teammates.
   * Synchronize position, Y-rotation, and head pitch via `MultiplayerSynchronizer`.

---

## Phase 2: Tactile Physics & Tool Interaction System
**Goal:** Droids can grab, drop, throw, and activate physical tools and heavy pod parts across the network.

1. **Grabbable Base Class (`GrabbableProp.gd` extending `RigidBody3D`):**
   * **Light Tools** (Wrench, Extinguisher, Welder, Radiator Brush, Shop Rags): Snap smoothly to the player's `HoldPoint` (physics disabled while held, re-enabled on drop/throw with inherited camera velocity).
   * **Heavy Parts** (Spare Turbine, Energy Binder, Fresh Nose Cone, Coolant Canister): Slow the carrying droid's movement speed by 35% and disable sprinting, encouraging players to throw or relay parts across the pit bay.
2. **Server-Validated Grab/Throw Loop:**
   * Client presses `E` (Interact) → Raycast hits a `GrabbableProp` → sends `request_grab(prop_path)` RPC to Host.
   * Host verifies the prop isn't already held, assigns `held_by_peer_id`, disables server physics simulation on the prop, and replicates the held state to all peers.
   * Client presses `G` or Right-Click → sends `request_throw(impulse_vector)` RPC → Host re-enables physics and applies central impulse.
3. **Tool Primary Action (`Left-Click`):**
   * Holding Left-Click triggers an active state (`is_using_tool = true`) synced to peers, activating local particle emitters (`GPUParticles3D` foam, welding sparks, wrench ratchet animation) and a short-range `ShapeCast3D` / `Area3D` check against Pod Racer fault zones.

---

## Phase 3: The Pod Racer & Pit-Stop Loop (Expanded Faults & Maintenance)
**Goal:** Complete one full 30-second pit stop cycle featuring comprehensive pod subsystems, mechanical failures, and servicing tasks.

1. **Pod Racer Scene (`PodRacer.tscn` Subsystems):**
   * **Propulsion & Power:**
     * *Left/Right Turbines:* Can catch fire (`ON_FIRE`), crack (`DAMAGED`), or have clogged radiator fins / blocked air intakes requiring clearing.
     * *Power Couplers & Inverters:* Prone to electrical shorts (sparking nodes requiring wrench tightening or fuse swaps).
     * *Energy Binder:* Central power core that can drain or deplete, requiring a swap with a charged binder from the bay rack.
     * *Ignition Failure:* Turbine starter fails to turn over. Requires either a cooperative **Jump Start** (hooking up a portable jumper cable / battery prop from the wall charger) or a droid **Manual Spin** (grabbing the turbine blade/housing and pressing Interact repeatedly to manually crank it over against compression resistance).
   * **Mechanical & Actuation:**
     * *Control Surfaces & Flaps:* Jammed actuators or disconnected linkages requiring a pry/wrench fix.
     * *Damaged Piston / Cylinders:* Internal engine components requiring welding or replacement.
     * *Nose Cone:* Can detach or shatter on impact, requiring a fresh replacement nose cone bolted on.
   * **Fluids & Cooling:**
     * *Coolant Leaks:* Pierced coolant lines or low reservoirs causing overheating, requiring coolant canister refills and patching.
     * *Refueling:* Fuel port connection requiring hose attachment and pump activation.

2. **Fault Resolution Rules & Tool Mapping:**
   * `ON_FIRE` → Extinguisher foam first, then Welder.
   * `IGNITION_FAILURE` → Battery Jump Start cable OR Manual Turbine Crank (interact mash).
   * `DAMAGED_PISTON` / `DAMAGED_TURBINE` → Plasma Welder repair or complete part swap.
   * `CLOGGED_FIN` / `BLOCKED_INTAKE` → Brush/Vacuum tool or air blast.
   * `COOLANT_LEAK` → Coolant canister top-off + wrench patch.
   * `MISSING_NOSE_CONE` → Slot fresh nose cone from parts rack and secure bolts.
   * `JAMMED_ACTUATOR` / `LOOSE_COUPLER` → Wrench calibration / tightening.

3. **Pit-Stop State Machine (`PitStopManager.gd`):**
   * **Approaching:** Pod slides into the bay (`Tween` + engine roar SFX), rolling 4–7 randomized faults across the expanded system list based on race difficulty.
   * **Active Pit Stop (30s Countdown):** Diegetic overhead digital timer board in the garage counts down; faults emit thick smoke, sparks, electrical buzzing, and warning klaxons.
   * **Launch & Consequence:** At `00:00`, the pod blasts out of the bay. Unresolved faults degrade race placement telemetry on the pit wall monitor or trigger mid-race explosions.

---

## Phase 4: "Friendslop" Chaos, Spatial Audio & Polish
**Goal:** Elevate the slapstick comedy and social energy.

1. **Slapstick Hazards & Friction:**
   * **Oil Slicks & Coolant Spills:** Leaking pods or ruptured coolant lines leave slippery oil/coolant decals on the hangar bay floor. Stepping or sprinting across an oil slick causes droids to lose traction, slide uncontrollably, and trigger a brief physics tumble (1.5 seconds) that drops any held tools or spare parts.
   * **Friendly Fire Knockback:** Firing a fire extinguisher point-blank at a teammate pushes them backward; tossing heavy parts or nose cones at a friend knocks them over if they aren't catching.
2. **Spatial Audio (`AudioStreamPlayer3D`):**
   * Directional Doppler scream as pods fly past the open bay doors.
   * Metallic clangs scaled by impact velocity when tools hit the concrete floor.
   * Expressive robotic voice-synth barks mapped to quick-chat keys.
3. **Shop, Upgrades & Washing Shop Rags:**
   * **Dirty vs. Clean Shop Rags (Slapstick Maintenance Loop):**
     * *Greasy Rags:* Used by droids to wipe down greasy engine cowlings, clean grimy instrument glass, or mop up small oil slicks. Rags start clean, but become **grease-soaked / oil-stained** after 2–3 uses, turning them heavy and slippery.
     * *Washing Station / Solvent Basin:* A corner wash-tank station in the garage where players must dunk dirty rags into solvent and scrub them clean (interact button mashing or holding) before they can be reused effectively. Throwing a greasy rag at a teammate leaves an oily smudge on their visor screen!
   * **Scrap Economy & Upgrades (`GarageShopTerminal.tscn`):**
     * Earn scrap credits based on pit stop speed, unblemished subsystems, and race placement.
     * Purchase cosmetics (paint jobs, visor glows, antenna toppers) and garage upgrades (faster pneumatic wrenches, wider extinguisher cones, automated coolant feeds, anti-slip floor coatings, and solvent station drying speed).
