# Changelog – GreysBeGone

All notable changes to this project will be documented in this file.

---
## [1.4.1] - 2026-12-09
### Changed
- Interface version upgrade retail (120107).
- Greys are now sold before repairing, so their gold can pay for the repair. If you are still short, the repair happens as soon as you have enough gold while the vendor is open.
- Greys are sold in small batches instead of all at once, so the server no longer drops sales when your bags are full of junk.

### Fixed
- Stats and the "Sold greys" message only count greys that actually left your bags, and no longer miss the value of items that were not cached yet.
- The chat message now says how many greys were sold, and warns if some could not be sold.

## [1.4.0] - 2026-11-28
### Added
- `/gbg stats` opens a small, movable stats window (Escape closes it): number of greys sold, gold from greys, gold spent on repairs, and the net result. Rows for this session (starts at login, survives `/reload`), this character's total, and a sum over all your characters. The window updates live while a vendor is open.
- `/gbg stats reset` resets the current character's stats.
- Minimap button (drag to move, `/gbg minimap` to hide) and a LibDataBroker feed for Titan Panel and other bars. Both show this session's net gold, have a stats tooltip, and open the stats window on click.
- Addon icon in the AddOns list.

## [1.3.9] - 2026-11-05
- Added WoW Forever support (interface 16001)

## [1.3.8] - 2026-10-14
### Fixed
- Lua error on retail 12.x: `GetItemInfo` and `GetCoinTextureString` are no longer globals.
- Grey detection now uses bag item info directly, so uncached items are no longer skipped.
- `/gbg sell` now only works with a vendor open (previously it could equip or use grey items).

## [1.3.7] - 2026-10-14
- Interface version upgrade retail (120105)

## [1.3.6] - 2026-10-05
- Interface version upgrade retail (120100)

## [1.3.5] - 2026-09-26
- Interface versions upgrade

## [1.3.4] - 2026-07-08
- Interface versions upgrade 

## [1.3.3] - 2026-06-04
- Interface versions upgrade 

## [1.3.2] - 2026-04-27
- Greys stopped being sold. 

## [1.3.1] - 2026-04-27
- version upgrade

## [1.3.0] - 2026-04-27
### Added
- `/gbg chatty` command to toggle whether the addon prints "No greys to sell."
- Status output now includes both auto-repair and no-grey message settings.

### Changed
- Junk detection now uses instant item info to avoid delayed item cache issues when selling.

---
## [1.2.6] - 2026-03-04
- Interface version update retail

---
## [1.2.1] - 2025-12-12
- Interface version update
- Add support classic era

---
## [1.2.0] - 2025-09-24
- Interface version update

## [1.1.0] – 2025-09-04
### Added
- `/gbg toggle` to enable/disable auto-repair
- `/gbg status` to show whether auto-repair is enabled
- SavedVariables (`GreysBeGoneDB`) to remember settings between sessions

### Changed
- Prints a yellow message if there are no greys to sell

---

## [1.0.0] – 2025-08-28
### Added
- Auto-sells all grey-quality items when opening a vendor
- Auto-repairs gear if the vendor allows and you have enough gold
- Prints total gold gained from sales and spent on repairs
