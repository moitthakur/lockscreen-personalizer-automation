# Win11 Lock Screen Changer

PowerShell script that sets a new landscape photo as the Windows 11 lock screen. During holidays it searches for matching photos (Diwali, Christmas, Holi, and so on).

Task Scheduler runs it at logon, at 12:01 AM each day, and when the network connects.

## How it works

- Tries Unsplash first (full resolution), then Pixabay, then Wikimedia Commons.
- Rejects images narrower than 1920 px or in portrait.
- Alternates between `lockscreen_a.jpg` and `lockscreen_b.jpg`, so only two files are kept and Windows doesn't reuse a cached image.
- If every source fails, the lock screen stays unchanged.

## Requirements

- Windows 11
- Windows PowerShell 5.1 (included with Windows)
- Internet access when the script runs
- An Unsplash access key (recommended) and/or a Pixabay API key

## Setup

### 1. Get keys

- **Unsplash:** create an app at https://unsplash.com/developers and copy the **Access Key**.
- **Pixabay (optional):** the API key is on https://pixabay.com/api/docs/ after you sign in.

### 2. Save the keys

```powershell
setx UNSPLASH_ACCESS_KEY "your_unsplash_key"
setx PIXABAY_API_KEY "your_pixabay_key"
```

`setx` takes effect in new sessions. Restart the laptop once so the scheduled task sees the variables.

### 3. Copy the script

Put `UpdateLockScreen.ps1` in `C:\Wallpapers\`. The folder is created automatically if it's missing.

### 4. Set the lock screen to Picture

Settings → Personalization → Lock screen → **Personalize your lock screen** → **Picture**. Windows Spotlight will override the script.

### 5. Create the task

Task Scheduler → **Create Task…** (not Basic Task).

**General**
- Name: `Win11 Event Lock Screen`
- Select *Run only when user is logged on*

**Triggers**: add three.
1. At log on
2. Daily, 12:01 AM
3. On an event
   - Log: `Microsoft-Windows-NetworkProfile/Operational`
   - Source: `NetworkProfile`
   - Event ID: `10000`

   This fires when a connection comes up. Some Windows versions also log it on changes, so the script can run more than once. That's fine.

**Actions**: Start a program
- Program: `powershell.exe`
- Arguments: `-WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Wallpapers\UpdateLockScreen.ps1"`

**Conditions**: uncheck *Start the task only if the computer is on AC power*.

**Settings**
- Check *Run task as soon as possible after a scheduled start is missed*.
- If the task is already running: *Do not start a new instance*.

## Testing

Run it by hand:

```powershell
powershell.exe -ExecutionPolicy Bypass -File "C:\Wallpapers\UpdateLockScreen.ps1"
```

- A green `Unsplash:`, `Pixabay:` or `Wikimedia:` line means a photo was downloaded.
- A cyan `Applied lock screen:` line means it changed. Press Win + L to check.
- A yellow `All downloads failed` line means nothing changed. That's expected offline.

You can also right-click the task and choose **Run**. Check the History tab (enable it from the Action menu if it's off).

To test the network trigger, turn Wi-Fi off and on, then look for a new Event ID 10000 in Event Viewer under NetworkProfile → Operational.

## Customizing

- **Holiday dates and search text:** the `$Events` list at the top of the script.
- **Landscape searches:** `$LandscapeQueries`.
- **Minimum width:** `$MinWidth`.

## Troubleshooting

| Problem | Fix |
|---|---|
| Lock screen doesn't change | Set it to Picture, not Windows Spotlight. |
| `Pixabay failed (429)` | Rate limit from repeated tests. Wait a minute. |
| Always falls back to Wikimedia | The keys aren't visible to the task. Restart after `setx`, or check with `echo $env:UNSPLASH_ACCESS_KEY` in a new PowerShell window. |
| Task doesn't run at logon | Check the History tab and confirm the trigger is enabled. |

## Image licences

- Unsplash photos: [Unsplash License](https://unsplash.com/license).
- Pixabay photos: [Pixabay Content License](https://pixabay.com/service/license-summary/).
- Wikimedia Commons: each file has its own licence. Check the file page before public use.

The script only sets your lock screen. It doesn't keep or share the photos.

## Files

```
UpdateLockScreen.ps1   the script
README.md              this file
.gitignore             keeps downloaded images and keys out of git
```
