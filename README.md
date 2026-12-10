# Genshin Tracker

A small local app that shows your Genshin characters as copyable build cards and keeps snapshots so you can see what changed over time.

Per character: level, friendship, constellation, talents, weapon (level/refinement), stats, and artifacts (level, main stat, substats).

## Data sources (selectable in the app)

| Source | Characters | Login needed |
|---|---|---|
| **Enka** | Only those in your in-game Character Showcase | No |
| **HoYoLAB** | All owned characters | Yes (HoYoLAB cookies) |

## Requirements

- Windows with PowerShell 5.1+
- For HoYoLAB: a HoYoLAB account linked to your Genshin account

## Setup

1. Copy `config.example.json` to `config.json` and set `uid`.
2. **Enka:** add characters to your Character Showcase in-game and enable showing character details. Nothing else is needed.
3. **HoYoLAB only:** log in at hoyolab.com, press F12, go to Application > Cookies, and copy `ltuid_v2` and `ltoken_v2` into `config.json`. In HoYoLAB, make your Battle Chronicle public and enable **Show Character Details**.

## Run

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1
```

The browser opens at http://127.0.0.1:8787. Choose a source, click **Refresh**, and pick a character. Use the dropdown to compare against an older snapshot.

Without the UI: `.\fetch.ps1 -Source enka` or `.\fetch.ps1 -Source hoyolab`

## Files

| File | Purpose |
|---|---|
| `server.ps1` | Local web server and API (localhost only) |
| `fetch.ps1` | Fetches data, saves `data/latest-<source>.json` and `data/snapshots/` |
| `index.html` | The UI |
| `config.json` | Your UID and optional cookies (you create this) |

## Troubleshooting

- **"config.json not found":** the file must be named exactly `config.json` and sit in the same folder as `fetch.ps1`. Windows often hides extensions, so it may really be `config.json.txt`. Turn on View > Show > File name extensions in Explorer to check.
- **Weapon or artifact names show `?` (Enka source):** Enka's name table doesn't contain every item (often low-level gear). The PowerShell window prints the missing hash. In `names.json` add lines like `"3890291955": "Set Name"`. Overrides are checked first. **Important**: please give feedback on this repo with names.json. It is for everyones benefit if it grows.

## Notes

- Keep `config.json` private. The cookies work like a login token and are only sent to hoyolab.com.
- Both APIs are unofficial and may change. On HoYoLAB error `-10001`, set `"clientType": 4` in `config.json`.
- Enka showcase data can lag a few minutes behind the game and is cached by Enka.
- The app can't see which character is open in the game. Pick it from the list.