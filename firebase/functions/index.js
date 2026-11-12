// Mark: deletes accounts whose 15-day deletion grace period has ended.
// Requests are written by the app to Firestore `deletion_requests/{uid}`
// with a `deleteAt` timestamp; cancelling deletes the document.
//
// Deploy (needs the Blaze plan for scheduled functions):
//   cd firebase && firebase deploy --only functions,firestore:rules --project mark-aorigoon
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { logger } = require('firebase-functions');
const admin = require('firebase-admin');

admin.initializeApp();

exports.deleteDueAccounts = onSchedule(
  { schedule: 'every 6 hours', timeZone: 'Asia/Karachi', region: 'us-central1' },
  async () => {
    const db = admin.firestore();
    const due = await db
      .collection('deletion_requests')
      .where('deleteAt', '<=', admin.firestore.Timestamp.now())
      .limit(500)
      .get();

    for (const doc of due.docs) {
      const uid = doc.id;
      try {
        await admin.auth().deleteUser(uid);
        logger.info(`Deleted account ${uid}`);
      } catch (e) {
        if (e.code !== 'auth/user-not-found') {
          logger.error(`Could not delete ${uid}`, e);
          continue; // keep the request, retry next run
        }
      }
      // Any other per-user data would be removed here too.
      await doc.ref.delete();
    }
    logger.info(`Processed ${due.size} deletion request(s)`);
  },
);
