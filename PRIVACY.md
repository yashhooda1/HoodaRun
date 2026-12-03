# HoodaRun Privacy Policy

_Last updated: December 3, 2026_

HoodaRun helps you plan structured runs, send them to your Apple Watch, and review your splits and lactate threshold. It's built so that your data stays on your device unless you turn on one of the optional features below.

## What HoodaRun reads and writes

- **Apple Health:** with your permission, HoodaRun reads your running workouts, distance, heart rate, running speed and cardio fitness (VO₂ max). It uses them to show splits, match runs to your plan, and estimate your lactate threshold and training paces.
- **Apple Watch workouts:** with your permission, HoodaRun schedules the workouts you plan to the Workout app on your paired Apple Watch.
- **Calendar:** with your permission, HoodaRun adds your planned runs to your calendar and updates them when you reschedule.

## Workouts from yashhooda.ai (iCloud, optional)

The workout builder at yashhooda.ai/#hoodarun lets you sign in with your Apple ID and send a workout to your Watch. That workout is saved in **your own private iCloud database** for HoodaRun (Apple's CloudKit), under your Apple ID. HoodaRun reads it from there, schedules it, and marks it as scheduled.

- Only workout plans are stored there: the name, date, time, sport and steps. No health data.
- Your private iCloud database is visible only to you. The developer cannot see it.
- You can delete a workout from the builder's "Upcoming" list. You can also stop HoodaRun from using iCloud in **Settings → [your name] → iCloud**.

## Claude plans server (optional)

In **Claude plans**, you can connect HoodaRun to a training-plan server: either your own, or mcp.yashhooda.ai. Plans you build with Claude or ChatGPT then arrive in HoodaRun and on your Watch.

- HoodaRun downloads your planned workouts from the server. It uses an app token that's stored in your iPhone's Keychain.
- If you turn on **Share completed workouts**, HoodaRun also sends a summary of each finished workout so your plan can adapt: the workout type, start and end time, duration, distance, average and maximum heart rate, elevation gain, and the name of the device that recorded it. It never sends routes or individual heart-rate samples.

If you use mcp.yashhooda.ai, you create an account there with an email and password or with Sign in with Apple. For each account, the server keeps:

- your email, and either a hashed password or your Sign in with Apple account ID;
- your runner profile, if you save one (for example weekly mileage, a recent race, and the days and times you like to run);
- your planned workouts;
- your completed-workout summaries, kept for up to 400 days and 1,500 workouts.

Each account's data is kept separate and is never shared with other accounts, sold, or used for advertising. To delete your account and everything stored with it, sign in at **mcp.yashhooda.ai/account** and choose **Delete account**. If you signed in with Apple, this also removes HoodaRun from your Apple ID. Connecting Claude or ChatGPT is your choice, and what you send to them is governed by their own privacy policies.

## Strava (optional)

Strava is off until you connect your account in Settings. Once you do, HoodaRun uploads each run you record on your Apple Watch straight from your iPhone to your Strava account. Each upload includes the GPS route, distance, time, heart rate, laps, and the name of the workout you planned. After that, Strava's own privacy policy governs the activity.

- The sign-in tokens Strava issues are stored in your iPhone's Keychain.
- To finish sign-in, HoodaRun sends the one-time Strava authorization code, and later a refresh token, to a small service at yashhooda.ai. That service adds HoodaRun's app credentials and passes the request on to Strava. It never receives your workout or health data, and it does not store tokens.
- You can turn off auto-upload or disconnect at any time in **Settings → Strava**. You can also revoke access on strava.com under **Settings → My Apps**.

## What HoodaRun does not do

- HoodaRun has no analytics, advertising or tracking. The app itself has no account; an account exists only if you choose to use mcp.yashhooda.ai.
- Your health data leaves your iPhone only when you turn on Strava (to your Strava account) or **Share completed workouts** (as the summaries described above, to the plan server you chose). It is never sold or used for advertising or marketing.
- HoodaRun does not store health data in iCloud.

Apart from the optional features above, your workouts, plans and threshold history are stored only in the app on your iPhone. Deleting the app deletes them. You can turn off any permission at any time in **Settings → Health → Data Access & Devices → HoodaRun**, or in **Settings → Privacy & Security → Calendars**.

## Health disclaimer

HoodaRun gives training estimates for informational purposes only. It is not a medical device and does not give medical advice. Check with a doctor before starting a new training program.

## Children

HoodaRun is not directed at children under 13.

## Changes

If this policy changes, the updated version will be posted here with a new date.

## Contact

Questions? Email yash.hooda6@gmail.com.
