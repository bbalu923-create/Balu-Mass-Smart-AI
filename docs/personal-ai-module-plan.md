# Balu Personal AI module

## Product decision
Add Balu Personal AI inside the existing Balu Mass Smart AI Android app. Do not create a second app or APK.

## Protected baseline
The currently working Missed Call Alerts, Battery Alerts, and WhatsApp Alerts are protected. Do not refactor their Flutter settings, MethodChannel contract, notification listener, call-log observer, battery receiver, or voice-alert paths as part of this module. Any later integrated build must regression-test all three.

## Personal AI goals
- Automatic monitoring of information that Android and the user-authorized apps make available.
- On-demand Tamil/Tanglish question answering from locally stored user-entered and permission-accessible data.
- A separate Personal AI dashboard and isolated data/service layer.
- Due-date reminders for electricity bills, credit cards, loans/EMIs, mobile recharge, internet/DTH, and other recurring bills.
- A daily overview of upcoming payments and tasks.

## Data access boundaries
- GPay bill dates are not assumed to be directly readable. Use only explicit user sharing/export, supported notification previews, or manual entry where available.
- Gmail monitoring requires an explicit supported account connection and permission; do not scrape the Gmail UI or request passwords.
- SMS and notification access must be permission-based, limited to relevant bill/payment information, and transparent to the user.
- Never claim complete phone-wide monitoring. Show the source and last-updated time for each item; mark unavailable data as needing manual entry.
- No payment, transfer, or bill settlement should happen automatically. The assistant may remind and open the relevant app/site only after user action.

## Implementation approach
1. Keep this module on the feature/personal-ai-module branch until reviewed.
2. Add the Personal AI UI and data model in new files, separate from the existing alerts implementation.
3. Add isolated, opt-in ingestion adapters only after confirming the platform source and permissions.
4. Preserve existing local data keys and app/package identity.
5. Test the Personal AI module and regression-test Missed Call, Battery, and WhatsApp alerts before proposing one combined APK.
6. Do not build or distribute an APK until the user explicitly approves the final combined update with “OK”.
