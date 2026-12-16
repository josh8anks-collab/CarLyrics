# CarLyrics

Synced lyrics for whatever you're playing on Spotify, on your iPhone and on the **CarPlay Dashboard**.
No Mac needed: GitHub builds the app in the cloud, and you install it from Windows.

It shows lyrics on CarPlay in two ways, the same approach the "Dynamic Lyrics" App Store apps use:

1. **Live Lyrics widget.** Add it to your CarPlay Dashboard (iOS 26+). When a song starts, the app hands the widget
   the whole song's timed lyrics, and iOS switches lines at the right moments on its own.
2. **Live Activity (Car Mode).** A lyrics card that appears on the CarPlay Dashboard, Lock Screen and Dynamic Island.

Lyrics come from LRCLIB (lrclib.net), a free, community-made library of synced lyrics. Each match is checked against
the song's title, artist and length (within 2.5 s). Playback info comes from the Spotify Web API.

---

## What you need

- iPhone on **iOS 26 or newer**, plus its USB cable
- A **Windows** PC
- **Spotify Premium** (Spotify requires it for developer apps)
- A free **GitHub** account
- An **Apple ID**. A free one works, but the app has to be re-installed every 7 days (Sideloadly can do this for you).
  A paid Apple Developer account ($99/yr) avoids that.

---

## Step 1: Spotify developer app (5 min)
1. Go to https://developer.spotify.com/dashboard and sign in.
2. **Create app**. Use any name and description.
3. **Redirect URI**: `carlyrics://callback` (exactly), then click **Add**.
4. Check **Web API**. Save.
5. Open **Settings** and copy the **Client ID**. You'll paste it into the app later.
6. If there's a **User Management** tab, add your own Spotify email there.

## Step 2: Build the app on GitHub (10–20 min, mostly waiting)
1. Sign in at https://github.com and click **New repository**. Name it `CarLyrics`; Private is fine.
2. On the new repo page, click **uploading an existing file**. Drag in **everything inside** the `CarLyrics`
   folder, including the hidden `.github` folder. Click **Commit changes**.
   (If `.github` won't upload by dragging, create the file by hand: **Add file > Create new file**, name it
   `.github/workflows/build-ipa.yml`, and paste in the contents of that file.)
3. Open `project.yml` in the repo, click the pencil icon, change `com.yourname` to something unique
   (e.g. `com.jordansmith`), and commit.
4. Go to the **Actions** tab. If asked, enable workflows. The **Build iPhone app** run starts automatically after
   each commit, or click it and press **Run workflow**.
5. When it shows a green check, open the run and download **CarLyrics-ipa** under *Artifacts*. Unzip it to get
   **CarLyrics.ipa**.

If the run shows a red ✗, open it and copy the error lines. That's how to fix build problems without a Mac.

Note: GitHub's Mac build time is free for public repos. Private repos get a monthly allowance, and Mac minutes
use it up faster.

## Step 3: Install on your iPhone from Windows
1. On the iPhone: **Settings > Privacy & Security > Developer Mode**, turn it on, and restart.
2. On Windows, install **Sideloadly** from its official site (sideloadly.io). Follow its install notes. On Windows
   it needs Apple's iTunes and iCloud apps (the versions from Apple's website).
3. Plug in the iPhone, unlock it, and tap **Trust**.
4. Open Sideloadly, enter your Apple ID, drag in **CarLyrics.ipa**, and click **Start**.
   (Many people use a secondary Apple ID for sideloading tools.)
5. On the iPhone: **Settings > General > VPN & Device Management**, tap your Apple ID, then **Trust**.

With a free Apple ID, the app stops opening after 7 days. Re-run Sideloadly to refresh it, or turn on its
auto-refresh option.

## Step 4: First run
Open CarLyrics, paste your Spotify **Client ID**, tap **Connect Spotify**, and sign in.

---

## Using it in the car

**Set up once:** connect to CarPlay, open the CarPlay **Dashboard**, and add the **Live Lyrics** widget from the
widget gallery. You can also add it on your phone's Home Screen.

**Each drive:**
1. Open CarLyrics and tap **Start Car Mode**. The first time, allow location **While Using the App**. This only
   keeps the app awake while the phone is locked, so it notices song changes. Locations are ignored.
2. Play Spotify and lock your phone. The widget and the Live Activity card show the current line and the next one.
3. If a song's lyrics are early or late: gear icon > **This song** > adjust the timing in 0.1 s steps (saved per song).

Keep it glanceable while driving. The car layouts show only one or two lines on purpose.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| "Insecure/invalid redirect URI" | In the Spotify dashboard the redirect URI must be exactly `carlyrics://callback`. |
| Spotify error 403 | The account needs Premium, and your email should be under **User Management**. |
| "No lyrics found" | LRCLIB doesn't have that song yet. |
| Widget says "Open CarLyrics" but the app is working | Your install didn't get the App Group that links the app and the widget (some free-Apple-ID sideloading setups). Use Car Mode's Live Activity card instead, or install with a paid developer account. |
| Widget falls behind after many songs | iOS limits how often a widget can be refreshed in the background. The Live Activity card isn't limited this way, so use Car Mode as well. |
| Lyrics freeze when the phone is locked | Turn on *Keep running when phone is locked* in Settings, allow location, and restart Car Mode. |
| App won't open after a week | Re-install with Sideloadly (free Apple ID builds expire after 7 days). |

## Known limitations
- These are LRCLIB's lyrics, not Spotify's (Spotify doesn't offer lyrics to outside apps).
- Spotify doesn't push changes to outside apps, so the app checks about every 4 s. A skip can take a few seconds to show.
- The background keep-alive uses location. That's fine for personal use, but the App Store would reject it.

## Project layout
```
.github/workflows/build-ipa.yml  Cloud build → CarLyrics.ipa (plus unit tests)
project.yml                      XcodeGen spec (app, widget extension, tests)
Shared/                          Data shared by app + widget (Live Activity + widget snapshot)
CarLyrics/                       The app (Spotify sign-in, lyrics lookup, sync engine, screens)
CarLyricsWidget/                 Live Lyrics widget + Live Activity UI
CarLyricsTests/                  Unit tests (LRC parser, matching, playback clock, PKCE)
```
