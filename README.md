# GreysBeGone

> Because manually selling grey items is beneath you.

**GreysBeGone** is a lightweight World of Warcraft addon that automatically sells all grey-quality (junk) items from your bags whenever you open a vendor, and optionally auto-repairs your gear too. The gold gained (or lost) is printed to the chat frame so you can feel *productive* even though you're just standing next to an NPC.

---

## 💡 Features

- 🗑️ Auto-sells all grey items on vendor open
- 🔧 Auto-repairs gear if the vendor allows it
- 💬 Chat summary of gold gained from sales and gold spent on repairs
- 📊 Running totals of gold earned and spent (`/gbg stats`), per session and per character
- ⚙️ Optional toggle to disable auto-repair (`/gbg toggle`)
- 🌍 Cross-faction compatible: Works for **Alliance** and **Horde** (*peace through garbage management*)

---

## 📦 Installation

1. Download from [CurseForge](https://www.curseforge.com/wow/addons/greysbegone)
2. Extract the contents into your AddOns folder:
```
World of Warcraft\_classic_\Interface\Addons\GreysBeGone
```
3. Relaunch WoW or type /reload in-game

---

## 🧙 Commands

| Command        | Description                      |
|----------------|----------------------------------|
| `/gbg toggle`  | Enable/disable auto-repair       |
| `/gbg chatty`  | Toggle "No greys to sell" message |
| `/gbg status`  | Check current addon settings     |
| `/gbg sell`    | Sell greys now (vendor must be open) |
| `/gbg stats`   | Open/close a stats window: greys sold, gold from greys, repair costs and net, for this session, this character and all characters |
| `/gbg stats reset` | Reset this character's stats |
| `/gbg minimap` | Show/hide the minimap button |

The stats window can also be opened from the minimap button, or from Titan Panel and other LibDataBroker bars (ElvUI, ChocolateBar, Bazooka). In Titan Panel, add it from the right-click menu under the plugin list.

---

## 🛠️ Contributing

Bug reports, suggestions, and praise are welcome. Open an issue or submit a pull request, but remember: this addon is held together by Lua, caffeine, and spite.

---

## 📜 License

MIT – Do whatever, just don’t claim you wrote it unless you’re my alt.
