# o-link Support Matrix

This matrix is rebuilt from the current filesystem under `o-link/modules` and `o-link/lifecycle`.

It lists implementation folders that exist today. It does not guarantee every implementation is bug-free; it only verifies that the bridge ships that adapter in the current tree.

## Core and Framework Namespaces

| Namespace | Side | Implementation folders |
|-----------|------|------------------------|
| `callback` | shared | built-in shared module |
| `framework` | server + client | `es_extended`, `qb-core`, `qbx_core` |
| `character` | server + client | `es_extended`, `qb-core`, `qbx_core` |
| `multichar` | server + client | `es_extended`, `qb-core`, `qbx_core` |
| `job` | server + client | `es_extended`, `qb-core`, `qbx_core` |
| `money` | server + client | `es_extended`, `qb-core`, `qbx_core` (client also `_default`) |
| `license` | server | `es_extended`, `qb-core`, `qbx_core` |
| `inventory` | server + client | `ak47_qb_inventory` (see [ak47_qb_inventory](#ak47_qb_inventory)), `codem-inventory`, `codem-inventoryv2` (through the `ox_inventory` adapter, see [Codem Inventory V2](#codem-inventory-v2)), `core_inventory`, `hex_4_inventory`, `jpr-inventory`, `origen_inventory`, `ox_inventory`, `ps-inventory`, `qb-inventory`, `qs-inventory`, `tgiann-inventory` |
| `vehicles` | server | `esx_vehicleshop`, `qb-garages`, `qbx_vehicles` |
| `vehicleproperties` | client | `modules/vehicles/properties` |
| `entity` | server + client | built-in framework-agnostic module |
| `map` | server + client + NUI | built-in shared atlas, mode settings and coordinate helpers |
| `jobcount` | server | built-in framework-agnostic module |

### `inventory.AddTrunkItems` / `inventory.GetTrunkItems`

Reading and writing a vehicle trunk is not uniform across inventories. Callers must
gate on the **return value** -- `olink.supports()` cannot be used here, because the
default stub is itself callable and would report the namespace as available.

| Adapter | Write | Read | Container |
|---------|-------|------|-----------|
| `ox_inventory` | yes | yes | native trunk `trunk<plate>`, resolved from the vehicle entity |
| `codem-inventoryv2` | yes | yes | native trunk `trunk<plate>`, by plate; `netId` is ignored |
| `qb-inventory` | yes | yes | `trunk-<plate>` (v2 `CreateInventory`, v1 `inventory:server:addTrunkItems`) |
| `ak47_qb_inventory` | yes | yes | `trunk:<plate>`, plate trimmed |
| `origen_inventory` | yes | yes | stash `trunk_<plate>` |
| `tgiann-inventory` | yes | **no** | native secondary inventory `trunk` |
| `codem-inventory`, `core_inventory`, `hex_4_inventory`, `jpr-inventory`, `ps-inventory`, `qs-inventory`, `_default` | no | no | -- |

**`GetTrunkItems` returns `nil` when it cannot read, never `{}`.** An empty table would
be indistinguishable from an empty trunk, and a caller that persists whatever it reads
would erase its own record the first time it ran against an inventory that cannot read.
Treat a non-table return as "unknown", not as "empty".

**Pass the netId whenever you have one.** `AddTrunkItems(plate, items, netId)`,
`GetTrunkItems(plate, netId)` and `ClearStash(plate, 'trunk', netId)` all accept it.
ox_inventory resolves a vehicle inventory through the entity, and with only a plate it
scans world vehicles comparing `GetVehicleNumberPlateText` -- which is unreliable
server-side for entities created with `CreateVehicleServerSetter`
(citizenfx/fivem#2838). A job fleet vehicle has its plate stamped by the client, so
that scan never matches and the call fails until someone opens the trunk in game.

**Vehicles the framework does not own have no persistent trunk on ox_inventory.** It
saves against the owned-vehicle row (`UPDATE player_vehicles SET trunk = ? WHERE id = ?`)
using an id the framework supplies, and a job fleet vehicle has no such row -- so the
write matches nothing and the read comes back empty. A resource that wants storage to
survive on such a vehicle has to keep the contents itself and push them back on spawn.

Item entries accept either key spelling: `name` or `item`, and `count` or `amount`.

`ClearStash(plate, 'trunk')` empties the same container these write to.

### Codem Inventory V2

`codem-inventoryv2` binds the `ox_inventory` adapter, which then calls `exports['codem-inventoryv2']`. The `codem-inventory` adapter is for V1 only, because V2 changed those exports. V2 support is built from [Codem's documentation](https://codem.gitbook.io/codem-documentation/supreme-series/essentials/inventory-aio) and has not yet been tested on a live V2 server.

- Start `codem-lib`, `codem-inventory-images` and `codem-inventoryv2` before `o-link`.
- On qb-core, V2 creates `codem-inventory-qbcompat` to carry the name `qb-inventory`. Leave it running. o-link checks for V2 first and does not bind the `qb-inventory` adapter.
- In `Config.Overrides`, the value for V2 is `ox_inventory`.
- **Usable items:** V2 runs a framework usable-item callback only when the item's `consume` is unset or `0`. An item with a `consume` of 1 or more, or with a client `status`, `usetime` or `export`, never reaches the resource, and V2 may use it up with no effect. The item lists Oxide resources ship set none of these, so check any definition you wrote yourself, for example in V2's `data/items.lua`.
- Trunks and gloveboxes use plate ids (`trunk<plate>`, `glovebox<plate>`).
- Item pictures come from `nui://codem-inventory-images/images/`.

### ak47_qb_inventory

`ak47_qb_inventory` also carries the name `qb-inventory`. o-link checks for ak47 first and binds the `ak47_qb_inventory` adapter on the server, not the `qb-inventory` adapter. The client keeps the `qb-inventory` adapter, which counts the player's items correctly on ak47. Tested on ak47_qb_inventory 12.2 with QBCore.

- Start `ak47_qb_inventory` before `o-link`. o-link picks its adapters when it starts. If ak47 starts later, o-link uses its built-in fallback on the server, and every item, stash, trunk and shop call does nothing.
- Leave `Inventory` unset in `Config.Overrides`. Setting it to `ak47_qb_inventory` also moves the client to ak47's own adapter, which counts every item as zero on ak47 12.2.
- A stash opens only when a resource registered it through o-link or ak47 already has it saved. Any other stash id opens nothing.
- A new stash registered without a size gets 20 slots and 5 kg.
- Trunks and gloveboxes use ak47's ids, `trunk:<plate>` and `glovebox:<plate>`, with the spaces around the plate trimmed. A trunk that a resource fills before any player has opened it gets 35 slots and 60 kg on every vehicle.
- Shops registered through o-link open in ak47's shop screen. ak47 12.2 sells every item without a stock limit and does not limit shops to jobs.


## UI and Interaction

| Namespace | Side | Implementation folders |
|-----------|------|------------------------|
| `notify` | server + client | `brutal_notify`, `confirm`, `fl-notify`, `lation_ui`, `mythic_notify`, `okokNotify`, `oxide-notify`, `ox_lib`, `pNotify`, `r_notify`, `t-notify`, `wasabi_notify`, `zsxui` |
| `helptext` | server + client | server relay plus `cd_drawtextui`, `jg-textui`, `lab-HintUI`, `lation_ui`, `okokTextUI`, `oxide-helptext`, `ox_lib`, `zsxui`. Only `oxide-helptext` stacks prompts and keeps them per resource; the others show one at a time and receive structured prompts flattened to text |
| `target` | client | `oxide-target`, `ox_target`, `qb-target`, `sleepless_interact`, `tgiann-target` |
| `progressbar` | client | `esx_progressbar`, `keep-progressbar`, `lation_ui`, `oxide-progressbar`, `ox_lib`, `qb-progressbar`, `wasabi_uikit`, `zsxui` |
| `input` | client | `lation_ui`, `ox_lib`, `qb-input` |
| `menu` | client | `lation_ui`, `oxide-menu`, `ox_lib`, `qb-menu`, `wasabi_uikit` |
| `radial` | client | `oxide-menu`, `ox_lib` |
| `zones` | client | `oxlib`, `polyzone` |
| `placement` | client | `modules/placement` |
| `tablet` | server + client | `oxide-tablet` (no `_default`: the stubs return falsy so consumers fall back to their own UI). Hosts apps, home-screen widgets and push notifications |
| `hud` | client | `_default`, `oxide-hud`. Places other resources' on-screen panels around the HUD and relays its visibility; `_default` uses panels' own offsets and estimates the usual corner HUDs. `qbx_hud` has no provider: its hide/show events only toggle its vehicle panel, which its own loop shows again |

`notify` auto-detection selects one renderer. `ox_lib` is fallback-only unless
forced with `Config.Overrides.Notify = 'ox_lib'`; if multiple non-`ox_lib`
notify resources are running, set `Config.Overrides.Notify`.

`radial` auto-detection prefers `oxide-menu` as the full provider. The `ox_lib`
adapter remains available as a fallback/global registration provider; private
radials opened through `olink.radial.Open(data)` are exposed as global submenus.
Direct `lib.addRadialItem(...)` calls are not intercepted.

## Gameplay Systems

| Namespace | Side | Implementation folders |
|-----------|------|------------------------|
| `fuel` | client | `_default` (GTA's own fuel level), `bigDaddy-Fuel`, `cdn-fuel`, `esx-sna-fuel`, `lc_fuel`, `legacyfuel`, `okokGasStation`, `ox_fuel`, `ps-fuel`, `qb-fuel`, `qs-fuelstations`, `renewed-Fuel`, `ti_fuel`, `x-fuel` |
| `weather` | client; server v2 with `oxide-weather` | `_default`, `cd_easytime`, `night_natural_disasters`, `oxide-weather`, `qb-weathersync`, `renewed-weathersync` |
| `vehiclekey` | client | `cd_garage`, `f_realcarkeyssystem`, `jacksam`, `mk_vehiclekeys`, `mrnewbvehiclekeys`, `mVehicle`, `okokGarage`, `qb-vehiclekeys`, `qbx_vehiclekeys`, `qs-vehiclekeys`, `renewed-vehiclekeys`, `t1ger_keys`, `wasabi_carlock` |
| `vehicleOwnership` | server | `esx_vehicleshop`, `qb-garages`, `qbx_vehicles` |
| `death` | server + client | `_default`, `es_extended`, `qb-core`, `qbx_core` (all emit `olink:*:playerDied/Downed/Revived/playerDeathStateChanged` — see API.md for per-provider caveats; client `SetSuppressed` returns `false` on all of them) |
| `medical` | server + client | `oxide-medical` |
| `needs` | server + client | `es_extended`, `qb-core`, `qbx_core` (client also `_default`; ESX has no stress unless a `stress` status is registered) |
| `seatbelt` | client | `_default`, `qb-smallresources`, `qbx_seatbelt` |
| `voice` | client | `_default` (built-in voice), `pma-voice`, `saltychat` |
| `gang` | server + client | `es_extended`, `oxide-gangs`, `qb-core`, `qbx_core` |

## Economy, Services, and World

| Namespace | Side | Implementation folders |
|-----------|------|------------------------|
| `banking` | server | `fd_banking`, `kartik-banking`, `okokBanking`, `oxide-banking`, `qb-banking`, `renewed-banking`, `tgg-banking`, `tgiann-bank`, `wasabi_banking` |
| `phone` | server + client | `_default`, `gksphone`, `lb-phone`, `okokPhone`, `oxide-phone`, `qb-phone`, `qs-smartphone` (V3 + Lite), `qs-smartphone-pro`, `yseries` (per-function support below) |
| `clothing` | shared + server + client | `esx_skin`, `fivem-appearance`, `illenium-appearance`, `oxide-clothing`, `qb-clothing`, `rcore_clothing` |
| `dispatch` | server + client | `_default`, `bub-mdt`, `cd_dispatch`, `emergencydispatch`, `fd_dispatch`, `kartik-mdt`, `lb-tablet`, `linden_outlawalert`, `origen_police`, `oxide-dispatch`, `piotreq_gpt`, `ps-dispatch`, `qs_dispatch`, `redutzu-mdt`, `tk_dispatch`, `wasabi_mdt`. Server `UpdateAlert` (move an open alert) is `oxide-dispatch` only |
| `mdt` | server | `_default` (returns `false`), `oxide-police`. Fingerprints, cases, case entries and case evidence written by another resource with no officer |
| `doorlock` | server + client | `doors_creator`, `ox_doorlock`, `qb-doorlock`, `rcore_doorlock` |
| `housing` | server + client | `bcs-housing`, `esx_property`, `ps-housing`, `qb-apartments` (+ `qb-houses`), `qbx_properties`. `qb-apartments` and `qb-houses` count only when their database tables exist, so rcore_housing, which takes both names, gets no homes or starter apartments |
| `bossmenu` | server + client | `esx_society`, `qb-management`, `qbx_management` |
| `skills` | server + client | `_default`, `evolent_skills`, `ot_skills`, `pickle_xp` |
| `logger` | server + client | `ox_lib` (default), `oxide-logger` (optional, free; overrides ox_lib when installed) |

### `phone` per provider

"mail" means the phone cannot text from a named sender, so `SendMessage` delivers the text as mail. "no" returns the default (`false`, `nil` or `{}`). Every third-party column was written from the vendor's own documentation; none has been tested in game by Oxide.

| Provider | `GetPlayerPhone` | `GetSourceByNumber` | `GetNumbersByIdentifier` | `SendEmail` | `SendEmailOffline` | `SendMessage` | `SendNotification` | `IsOpen` (client) |
|----------|------|------|------|------|------|------|------|------|
| `gksphone` | yes | yes | no | yes | yes | yes | yes | yes |
| `lb-phone` | yes | yes | yes (equipped number) | yes | yes | mail | yes | yes |
| `okokPhone` | yes | yes | no | yes | no | yes | yes | yes |
| `qb-phone` | yes | yes | yes | yes | yes | mail | no | no |
| `qs-smartphone` (V3) | yes | no | no | yes | no | yes | yes | yes |
| `qs-smartphone` (Lite) | yes | no | no | yes | no | mail | no | yes |
| `qs-smartphone-pro` | yes | no | yes | yes | no | mail | yes | yes |
| `yseries` | yes | yes | yes | yes | yes | mail | yes | yes |
| `oxide-phone` | yes | yes | yes | yes | yes | yes | yes | yes |
| `_default` (no phone) | no | no | no | no | no | no | no | no |

The app-host functions (`RegisterApp`, `Open`, `Notify` and the rest) are implemented by `oxide-phone` only.

## Lifecycle Adapters

| Framework | Files |
|-----------|-------|
| `qb-core` | `lifecycle/qb-core/server.lua`, `lifecycle/qb-core/client.lua` |
| `qbx_core` | `lifecycle/qbx_core/server.lua`, `lifecycle/qbx_core/client.lua` |
| `es_extended` | `lifecycle/es_extended/server.lua`, `lifecycle/es_extended/client.lua` |
