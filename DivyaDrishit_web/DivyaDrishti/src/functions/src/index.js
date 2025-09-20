const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();

// SOS Alert Notifications
exports.sendSosNotification = functions.firestore
  .document("sos_alerts/{alertId}") // listen for SOS alerts
  .onCreate(async (snap, context) => {
    const alertData = snap.data();

    const payload = {
      notification: {
        title: "🚨 SOS Alert",
        body: `User ${alertData.userId} triggered SOS at (${alertData.latitude}, ${alertData.longitude})`,
      },
      data: {
        alertType: "SOS",
        latitude: alertData.latitude.toString(),
        longitude: alertData.longitude.toString(),
        timestamp: Date.now().toString(),
      },
    };

    const tokensSnapshot = await admin.firestore().collection("user_locations").get();
    const tokens = tokensSnapshot.docs.map(doc => doc.data().fcmToken).filter(Boolean);

    if (tokens.length > 0) {
      return admin.messaging().sendToDevice(tokens, payload);
    } else {
      console.log("No tokens available for SOS");
      return null;
    }
  });

// Medical Emergency Notifications
exports.sendMedicalNotification = functions.firestore
  .document("medical_emergencies/{alertId}") // listen for Medical emergencies
  .onCreate(async (snap, context) => {
    const alertData = snap.data();

    const payload = {
      notification: {
        title: "🚨 Medical Emergency",
        body: `User ${alertData.userId} triggered Medical emergency at (${alertData.latitude}, ${alertData.longitude})`,
      },
      data: {
        alertType: "Medical Emergency",
        latitude: alertData.latitude.toString(),
        longitude: alertData.longitude.toString(),
        timestamp: Date.now().toString(),
      },
    };

    const tokensSnapshot = await admin.firestore().collection("user_locations").get();
    const tokens = tokensSnapshot.docs.map(doc => doc.data().fcmToken).filter(Boolean);

    if (tokens.length > 0) {
      return admin.messaging().sendToDevice(tokens, payload);
    } else {
      console.log("No tokens available for Medical Emergency");
      return null;
    }
  });
