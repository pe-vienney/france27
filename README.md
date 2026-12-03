# France 27

An iOS app (SwiftUI) that tracks opinion polls for the 2027 French presidential election, built to adapt to **iPhone Duo** (folded and unfolded).

Data comes from the French Wikipedia page [Liste de sondages sur l'élection présidentielle française de 2027](https://fr.wikipedia.org/wiki/Liste_de_sondages_sur_l%27%C3%A9lection_pr%C3%A9sidentielle_fran%C3%A7aise_de_2027) (CC BY-SA 4.0, credited in the app). Each poll links to its official notice at the Commission des sondages.

The project, targets and Swift module are still named `Sondages2027` internally; only the name users see is "France 27".

## Getting started

1. Open `Sondages2027.xcodeproj` in Xcode 27 or later.
2. Signing uses the personal team `V3A5R4L4S5` and the bundle identifier `com.paulvienney.france27` (widget: `.widget`, watch app: `.watchkitapp`). Sign in to that Apple ID in Xcode → Settings → Accounts.
3. Run the app on the **iPhone Duo** simulator. Use Device Hub to switch between folded, open and half-open poses.

From the command line:

```sh
xcodebuild -project Sondages2027.xcodeproj -scheme Sondages2027 \
  -destination 'platform=iOS Simulator,name=iPhone Duo' test
```

## iPhone Duo design

This follows Apple's guidance in [Preparing your app for iPhone Duo](https://developer.apple.com/iphone-duo/prepare/):

- **The layout comes from size classes, not the device.** Apple's guidance: compact width on the outer display, regular width on the inner one. `HomeView` uses one column when compact (folded): chart, ranking, polls, campaign. When regular (unfolded, iPad) or wider than 700 pt (landscape), it uses a taller chart and lays the ranking out as a grid: 2 columns on iPhone Duo, 3 on a wide iPad.
- **No checks on the device, idiom, orientation or `UIScreen.main`.** Candidates and polls open on their own screen (`NavigationStack`) in both layouts.
- No fixed widths tied to a particular screen. Every orientation is supported.

## Structure

```
Sondages2027/
├── App/Sondages2027App.swift       entry point
└── Views/                          home (chart + ranking), polls, candidate
Shared/                             compiled into the iPhone app, the widget and the watch app
├── Models.swift                    Candidate, Poll, PollDataset (+ JSON decoding)
├── PollAverager.swift              weighted average (recency × √sample size), standings
├── PollStore.swift                 loads data (bundled or remote) and computes averages
├── polls.json                      dataset (generated from Wikipedia)
└── AppIcon.icon                    Liquid Glass icon (iPhone and Apple Watch)
Sondages2027Widget/                 home-screen and Lock Screen widget (top of the ranking)
SondagesWatch/                      Apple Watch app
Sondages2027Tests/                  Swift Testing tests (averager + dataset)
scripts/fetch_wikipedia_polls.py    Wikipedia → polls.json
```

## Updating the data

Polls update on their own:

1. **Every 3 hours**, the GitHub Action `.github/workflows/refresh-polls.yml` runs `scripts/fetch_wikipedia_polls.py`. If the polls, candidates or events changed, it commits the new `Shared/polls.json` to `main`. To refresh right away, open the Actions tab → *Refresh polls* → *Run workflow*.
2. **The iPhone app, widget and watch app** download that file from `https://raw.githubusercontent.com/pe-vienney/france27/main/Shared/polls.json` (`PollFeed`), check it and save it for the next launch. The copy built into the app is the offline fallback.
   - **iPhone:** when the app comes to the foreground (at most every 10 minutes), on pull-to-refresh, and in the background a few times a day when alerts are on (iOS picks the timing).
   - **Widget:** on each refresh, every 3 hours, and right away when the app sees new polls.
   - **Watch:** when the app is opened.
3. **Alerts:** the bell on the home page turns on a notification for each new poll ("Nouveau sondage Ifop · Le Pen 34 % · Mélenchon 17 % · Lisnard 15 %").

The repository must stay public for the apps to download the feed. To run the script by hand:

```sh
python3 scripts/fetch_wikipedia_polls.py   # rewrites Shared/polls.json only if the polls changed
```

The script uses only the Python standard library. It parses the **first-round** tables:

- **Hypotheses.** Each table row is one line-up of candidates. The pollster, date and sample cells span every line-up from the same poll (`surveyID`). Only the **broadest** line-up (the one with the most candidates) counts toward the average (`isPrimaryScenario`). The others can be viewed in the app.
- **Party columns** ("Candidat RN") use the name written in the cell (Le Pen, Bardella…). Otherwise the candidate shows up as "Cand. RN".
- **Cells spanning several columns** (joint candidacies) are counted once. Values like "<1" count as 0.5.
- **Full-width rows** (declarations, debates, withdrawals) become campaign `events`.
- A candidate is only ranked after appearing in at least 3 polls within the 28-day window.

### Safety checks

Anyone can edit Wikipedia, and whatever the job publishes reaches every installed app within hours. So both the script and the app check the data:

- **Links:** a poll's "Notice officielle" link is kept only if it points to the Commission des sondages or a known pollster's site (`TRUSTED_LINK_DOMAINS` in the script, `TrustedLinks` in the app), and always opens over https. Any other link is removed, so a vandalised page can't put a phishing link in the app. The "Source" link must point to wikipedia.org. If a new pollster appears, add its site to both lists.
- **Numbers and dates:** the script skips a line-up with a score outside 0–100 % or a total outside 85–115 %, and a poll dated in the future or ending before it starts. It ignores sample sizes outside 100–50,000 (using 1,000 instead). Each skip is printed as a warning in the job's log.
- **In the app:** `PollFeed.validate` applies the same limits to every download. If anything fails, the app ignores the whole file and keeps its last good data.

If Wikipedia changes the table layout, the script prints warnings or fails ("no polls parsed", or a sharp drop in the number of polls) and leaves the last good file in place. In the scheduled job, that failure shows up as a failed run, and GitHub emails you.

### Data format

```json
{
  "isSample": false,
  "source": { "name": "Wikipédia", "url": "https://fr.wikipedia.org/wiki/…", "license": "CC BY-SA 4.0", "revisionID": 241908354 },
  "updatedAt": "2026-12-03",
  "candidates": [{ "id": "marine-le-pen", "name": "Marine Le Pen", "shortName": "Le Pen", "party": "RN", "colorHex": "#2C3E9E" }],
  "polls": [{
    "id": "ifop-2026-11-30-h1", "surveyID": "ifop-2026-11-30", "pollster": "Ifop", "sponsor": null,
    "fieldworkStart": "2026-11-27", "fieldworkEnd": "2026-11-30", "sampleSize": 1694,
    "scenario": "Hypothèse 1", "scenarioIndex": 0, "isPrimaryScenario": true,
    "sourceURL": "https://www.commission-des-sondages.fr/notices/…pdf",
    "results": { "marine-le-pen": 34, "jean-luc-melenchon": 17 }
  }],
  "events": [{ "date": "2026-11-21", "text": "François Ruffin … retire sa candidature (21 novembre 2026)." }]
}
```

## Chart filters

The **Filtres** button at the top of the home page's toolbar (above the alerts bell and the light/dark menu) opens a panel where you can:

- **Choose institutes:** the average lines are recalculated from those institutes' polls only (cached in `PollStore.averageSeries(pollsters:)`). The ranking below always uses every institute.
- **Choose candidates:** by default the chart shows the top 7 of the average. You can add or remove anyone, including candidates no longer in the ranking.
- **Show or hide each individual poll** as dots.
- **Show or hide the margin of error:** a faint band around each line, the 95 % margin of error of a typical poll (median sample size of the polls in view).

Drag across the chart to read every line's value on a date: a dot marks each line, and the key below the chart turns into the readout.

Choices are saved (`@AppStorage("chartFilters")`), and a line under the chart summarises the active filters, with a reset button.

## App icon

`Shared/AppIcon.icon` is a Liquid Glass icon in Apple's layered format. The background is a system-generated gradient from one blue-tinted dark grey (#22252B, the same as the cards in dark mode), and the three bars (bleu, blanc, rouge) are separate glass layers with specular highlights and translucency. The system renders the default, dark, clear and tinted variants, and Xcode generates flat images for older iOS versions. Open it in **Icon Composer** (Xcode → Open Developer Tool) to adjust colours, glass or layers; the bar artwork is plain SVG in `AppIcon.icon/Assets/`.

## Apple Watch

`SondagesWatch` is a standalone watchOS app (watchOS 11+), embedded in the iPhone app: installing the iPhone app offers it on the paired watch, and it also works without the phone (`WKRunsIndependentlyOfCompanionApp`).

- **Home:** the top 10 of the polling average with the 30-day change, then the latest 6 polls.
- **Candidate:** average, three-month trend chart, latest polls.
- **Poll:** results of the line-up used in the average, as bars.

It uses the same `PollStore` and `polls.json` as the iPhone app. Run it with the **SondagesWatch** scheme on an Apple Watch simulator. If you change the app's bundle identifier, update the watch app's (`<app id>.watchkitapp`) and its `WKCompanionAppBundleIdentifier`.

## Widget

`Sondages2027Widget` shows the top of the polling average in every size:

- **Home Screen:** small (top 4), medium (top 4 with bars and change), large (top 12), extra large on iPad (top 16 in two columns).
- **Lock Screen:** inline (top 2), circular (leader's gauge), rectangular (top 3).

It reads the same `Shared/polls.json` as the app and computes the ranking with the same code (`PollDataset.currentStandings()`). If you change the app's bundle identifier, change the widget's too (`<app id>.widget`).

## Next steps

- **Second round**: add head-to-head matchups (`round: 2`).
- **Average**: correct for house effects (pollster bias) and cap each pollster's weight.
- **Extras**: a countdown once the election date is set; a shared App Group so the widget reuses the app's download instead of fetching its own (needs real bundle IDs).
