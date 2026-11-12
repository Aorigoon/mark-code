# Account deletion backend

1. Firebase console > Build > Firestore Database > Create database (production mode).
2. Upgrade the project to the Blaze plan (scheduled functions need it; this job stays inside the free quota).
3. `npm i -g firebase-tools && firebase login`
4. `cd firebase/functions && npm install && cd ..`
5. `firebase deploy --only functions,firestore:rules --project mark-aorigoon`

The app writes `deletion_requests/{uid}` with `deleteAt` = now + 15 days (AccountDeletion.graceDays).
`deleteDueAccounts` runs every 6 hours and deletes accounts past `deleteAt`.
If the user opens the app after the date, the app also deletes the account itself.
To change the period, edit `graceDays` in lib/services/account_deletion.dart (and the 14-day minimum in firestore.rules).
