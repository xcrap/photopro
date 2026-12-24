<!--
Keep this in step with the app: Settings > Privacy, PrivacyInfo.xcprivacy and the App Privacy answers
in App Store Connect. The app and App Store Connect link to this file on the main branch.
-->

# PhotoPro privacy policy

Effective date: December 24, 2026

PhotoPro is published by César Couto. In this policy, "we" means that publisher.

PhotoPro has no accounts, no advertising and no analytics, and it does not track you. We run no servers for the app and receive none of the data described below. The app does send some data to other services so that they can return a forecast, terrain, places and maps.

## Your location

PhotoPro calculates light, Sun and Moon times for a place. You can let it use your iPhone's location, search for a place, type coordinates or pick a point on the map. The app asks for your location only while you use it. It works without that permission, and you can turn off GPS in the app or change the permission in the iPhone's Settings.

The calculations are done on your iPhone.

## Widgets and alerts

If you add a widget or turn on alerts, PhotoPro also loads forecasts while it is closed: for the last place it showed and for the saved places you turn on in the alert settings. It does not read your location while it is closed. The alerts are planned on your iPhone and shown by iOS. No server sends them, so nobody else learns which ones you get.

## What the app sends, and to whom

| Service | What it receives | Why |
|---|---|---|
| [Open-Meteo](https://open-meteo.com/en/terms) | The coordinates of the current place, and of the saved places you turn on for alerts, rounded to two decimals (about 1 km) | To return the weather forecast and the time zone |
| [Terrain Tiles on Amazon S3](https://aws.amazon.com/privacy/) | The numbers of the elevation map squares around the current place. The smallest squares are up to about 10 km wide, so they show the general area | To calculate the skyline |
| [Apple Maps](https://www.apple.com/legal/privacy/data/en/apple-maps/) | The text of your place searches, the exact coordinates of a place whose name or time zone is looked up, and the map area you view | To find and name places, find their time zone and draw the map |

As with any internet request, each service also sees your IP address, and the name and version of the app. PhotoPro adds no name, account or device identifier of yours.

Open-Meteo says that its server logs may contain coordinates and are deleted after 90 days. Amazon and Apple handle requests under their own policies, linked above.

## What stays on your iPhone

- The current place, your saved places and your settings, including your scoring presets and the alerts you chose
- Recent weather forecasts: those of the last 24 hours, and older ones among the 20 most recent
- A copy of the current place, its forecast and the active scoring rules for the widgets, which only PhotoPro and its widgets can open
- Downloaded terrain, up to 200 MB

We cannot see any of it, so we have nothing of yours to show, correct or delete. Places, settings and forecasts can be part of your iPhone's backups. Deleting the app deletes this data from the iPhone. You can delete a saved place in the app's Settings at any time.

## Crash reports

PhotoPro contains no crash reporting of its own. If you have chosen in iOS to share analytics with app developers, or if you use a TestFlight version, Apple may give us crash reports and usage statistics under its own terms.

## Children

PhotoPro is not directed at children, and we do not knowingly collect data from them.

## Changes and contact

If the app starts to send or store other data, we will update this policy and its date.

Questions or requests: [open an issue on GitHub](https://github.com/xcrap/photopro/issues). Issues are public, so leave personal details out.
