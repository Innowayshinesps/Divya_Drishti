import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:math' as math;
import 'dart:io';

class EmergencyService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Emergency types
  static const String MEDICAL = 'medical';
  static const String SOS = 'sos';

  // Collections for security personnel
  static const String MEDICAL_SECURITY_COLLECTION = 'medical_security';
  static const String SOS_SECURITY_COLLECTION = 'sos_security';

  // Collections for emergencies
  static const String MEDICAL_EMERGENCY_COLLECTION = 'medical_emergencies';
  static const String SOS_ALERT_COLLECTION = 'sos_alerts';

  /// Generate unique device identifier using device_info_plus
  static Future<String> _generateUniqueUserId() async {
    try {
      DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
      String deviceId;

      if (Platform.isAndroid) {
        AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        // Using available properties: model, brand, device, id, fingerprint
        deviceId = '${androidInfo.model}_${androidInfo.brand}_${androidInfo.device}_${androidInfo.id}_${androidInfo.fingerprint}';
      } else if (Platform.isIOS) {
        IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        // Using identifierForVendor which is the recommended unique identifier for iOS
        deviceId = '${iosInfo.model}_${iosInfo.identifierForVendor ?? iosInfo.name}';
      } else {
        // Fallback for other platforms
        deviceId = 'unknown_${DateTime.now().millisecondsSinceEpoch}';
      }

      // Create a hash-like shortened version to avoid very long IDs
      final hash = deviceId.hashCode.abs();
      return 'user_$hash';
    } catch (e) {
      print('Error generating device ID: $e');
      return 'user_${DateTime.now().millisecondsSinceEpoch}';
    }
  }

  /// Register security personnel for emergency response
  static Future<bool> registerSecurityPersonnel({
    required String securityType,
    required Position position,
    String? deviceToken,
  }) async {
    try {
      String userId = await _generateUniqueUserId();
      String collectionName;

      // Determine collection based on security type
      if (securityType == MEDICAL) {
        collectionName = MEDICAL_SECURITY_COLLECTION;
      } else {
        collectionName = SOS_SECURITY_COLLECTION;
      }

      Map<String, dynamic> data = {
        'user_id': userId,
        'latitude': position.latitude,
        'longitude': position.longitude,
        'status': 'active',
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
        'location_metadata': {
          'accuracy': position.accuracy,
          'altitude': position.altitude,
          'heading': position.heading,
          'speed': position.speed,
        },
      };

      if (deviceToken != null && deviceToken.isNotEmpty) {
        data['device_token'] = deviceToken;
      }

      // Check if user already exists and update, otherwise create new
      QuerySnapshot existingUser = await _firestore
          .collection(collectionName)
          .where('user_id', isEqualTo: userId)
          .get();

      if (existingUser.docs.isNotEmpty) {
        // Update existing user
        await existingUser.docs.first.reference.update({
          'latitude': position.latitude,
          'longitude': position.longitude,
          'status': 'active',
          'updated_at': FieldValue.serverTimestamp(),
          'location_metadata': data['location_metadata'],
          if (deviceToken != null) 'device_token': deviceToken,
        });
        print('Updated existing security personnel: $userId');
      } else {
        // Create new user
        DocumentReference docRef = await _firestore
            .collection(collectionName)
            .add(data);
        print('Registered new security personnel with ID: ${docRef.id}');
      }

      return true;
    } catch (e) {
      print('Error registering security personnel: $e');
      return false;
    }
  }

  /// Save emergency alert to Firestore
  static Future<bool> saveEmergencyAlert({
    required String emergencyType,
    required Position position,
    String? additionalInfo,
    String? severity,
    String? description,
  }) async {
    try {
      String collectionName;
      Map<String, dynamic> data = {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'timestamp': FieldValue.serverTimestamp(),
        'created_at': DateTime.now().toIso8601String(),
        'status': 'active',
        'emergency_type': emergencyType,
        'priority': _getPriorityForType(emergencyType),
        'title': _getTitleForType(emergencyType),
        'description': description ?? _getDescriptionForType(emergencyType),
      };

      if (additionalInfo != null && additionalInfo.isNotEmpty) {
        data['additional_info'] = additionalInfo;
      }

      if (severity != null && severity.isNotEmpty) {
        data['severity'] = severity;
      }

      // Route to appropriate collection
      if (emergencyType == MEDICAL) {
        collectionName = MEDICAL_EMERGENCY_COLLECTION;
      } else {
        collectionName = SOS_ALERT_COLLECTION;
      }

      // Add location metadata
      data['location_metadata'] = {
        'accuracy': position.accuracy,
        'altitude': position.altitude,
        'heading': position.heading,
        'speed': position.speed,
      };

      // Save to Firestore
      DocumentReference docRef = await _firestore
          .collection(collectionName)
          .add(data);

      print('Emergency alert saved with ID: ${docRef.id} in collection: $collectionName');
      return true;
    } catch (e) {
      print('Error saving emergency alert: $e');
      return false;
    }
  }

  /// Update security personnel status
  static Future<bool> updateSecurityStatus({
    required String securityType,
    required String userId,
    required String status,
    Position? position,
  }) async {
    try {
      String collectionName = securityType == MEDICAL
          ? MEDICAL_SECURITY_COLLECTION
          : SOS_SECURITY_COLLECTION;

      QuerySnapshot userQuery = await _firestore
          .collection(collectionName)
          .where('user_id', isEqualTo: userId)
          .get();

      if (userQuery.docs.isEmpty) {
        print('User not found: $userId');
        return false;
      }

      Map<String, dynamic> updateData = {
        'status': status,
        'updated_at': FieldValue.serverTimestamp(),
      };

      if (position != null) {
        updateData['latitude'] = position.latitude;
        updateData['longitude'] = position.longitude;
        updateData['location_metadata'] = {
          'accuracy': position.accuracy,
          'altitude': position.altitude,
          'heading': position.heading,
          'speed': position.speed,
        };
      }

      await userQuery.docs.first.reference.update(updateData);
      return true;
    } catch (e) {
      print('Error updating security status: $e');
      return false;
    }
  }

  /// Update emergency status
  static Future<bool> updateEmergencyStatus({
    required String documentId,
    required String emergencyType,
    required String status,
  }) async {
    try {
      String collection = emergencyType == MEDICAL
          ? MEDICAL_EMERGENCY_COLLECTION
          : SOS_ALERT_COLLECTION;

      await _firestore
          .collection(collection)
          .doc(documentId)
          .update({
        'status': status,
        'updated_at': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (e) {
      print('Error updating emergency status: $e');
      return false;
    }
  }

  /// Get active security personnel by type
  static Stream<QuerySnapshot> getActiveSecurityPersonnel(String securityType) {
    String collection = securityType == MEDICAL
        ? MEDICAL_SECURITY_COLLECTION
        : SOS_SECURITY_COLLECTION;

    return _firestore
        .collection(collection)
        .where('status', isEqualTo: 'active')
        .snapshots();
  }


  /// Get active emergencies stream by type
  static Stream<QuerySnapshot> getActiveEmergencies(String emergencyType) {
    String collection = emergencyType == MEDICAL
        ? MEDICAL_EMERGENCY_COLLECTION
        : SOS_ALERT_COLLECTION;

    return _firestore
        .collection(collection)
        .where('status', isEqualTo: 'active')
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  /// Get all emergencies for a specific type
  static Stream<QuerySnapshot> getAllEmergencies(String emergencyType) {
    String collection = emergencyType == MEDICAL
        ? MEDICAL_EMERGENCY_COLLECTION
        : SOS_ALERT_COLLECTION;

    return _firestore
        .collection(collection)
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots();
  }

  /// Get security personnel within radius
  static Future<List<Map<String, dynamic>>> getSecurityPersonnelInRadius({
    required double centerLat,
    required double centerLng,
    required double radiusKm,
    required String securityType,
    int limit = 10,
  }) async {
    try {
      String collection = securityType == MEDICAL
          ? MEDICAL_SECURITY_COLLECTION
          : SOS_SECURITY_COLLECTION;

      // Note: This is a basic implementation. For production, consider using
      // geohash queries for better performance
      QuerySnapshot snapshot = await _firestore
          .collection(collection)
          .where('status', isEqualTo: 'active')
          .get();

      List<Map<String, dynamic>> nearbyPersonnel = [];

      for (var doc in snapshot.docs) {
        Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
        double lat = (data['latitude'] as num).toDouble();
        double lng = (data['longitude'] as num).toDouble();

        double distance = _calculateDistance(centerLat, centerLng, lat, lng);

        if (distance <= radiusKm) {
          data['document_id'] = doc.id;
          data['distance_km'] = distance;
          nearbyPersonnel.add(data);
        }
      }

      // Sort by distance
      nearbyPersonnel.sort((a, b) =>
          (a['distance_km'] as double).compareTo(b['distance_km'] as double));

      return nearbyPersonnel.take(limit).toList();
    } catch (e) {
      print('Error getting security personnel in radius: $e');
      return [];
    }
  }

  /// Delete old emergencies and inactive security personnel (for cleanup)
  static Future<void> cleanupOldData({int daysOld = 30}) async {
    try {
      final cutoffDate = DateTime.now().subtract(Duration(days: daysOld));
      final cutoffTimestamp = Timestamp.fromDate(cutoffDate);

      WriteBatch batch = _firestore.batch();
      int deleteCount = 0;

      // Clean old medical emergencies
      final medicalQuery = await _firestore
          .collection(MEDICAL_EMERGENCY_COLLECTION)
          .where('timestamp', isLessThan: cutoffTimestamp)
          .get();

      for (var doc in medicalQuery.docs) {
        batch.delete(doc.reference);
        deleteCount++;
      }

      // Clean old SOS alerts
      final sosQuery = await _firestore
          .collection(SOS_ALERT_COLLECTION)
          .where('timestamp', isLessThan: cutoffTimestamp)
          .get();

      for (var doc in sosQuery.docs) {
        batch.delete(doc.reference);
        deleteCount++;
      }

      // Clean inactive security personnel (haven't updated in X days)
      final inactiveMedical = await _firestore
          .collection(MEDICAL_SECURITY_COLLECTION)
          .where('updated_at', isLessThan: cutoffTimestamp)
          .get();

      for (var doc in inactiveMedical.docs) {
        batch.delete(doc.reference);
        deleteCount++;
      }

      final inactiveSos = await _firestore
          .collection(SOS_SECURITY_COLLECTION)
          .where('updated_at', isLessThan: cutoffTimestamp)
          .get();

      for (var doc in inactiveSos.docs) {
        batch.delete(doc.reference);
        deleteCount++;
      }

      await batch.commit();
      print('Cleaned up $deleteCount old records');
    } catch (e) {
      print('Error cleaning up old data: $e');
    }
  }

  /// Get statistics for dashboard
  static Future<Map<String, dynamic>> getSystemStats() async {
    try {
      Map<String, dynamic> stats = {
        'medical_security_active': 0,
        'medical_security_total': 0,
        'sos_security_active': 0,
        'sos_security_total': 0,
        'active_medical_emergencies': 0,
        'total_medical_emergencies': 0,
        'active_sos_alerts': 0,
        'total_sos_alerts': 0,
      };

      // Medical security stats
      final medicalSecurityAll = await _firestore
          .collection(MEDICAL_SECURITY_COLLECTION)
          .get();
      stats['medical_security_total'] = medicalSecurityAll.docs.length;

      final medicalSecurityActive = await _firestore
          .collection(MEDICAL_SECURITY_COLLECTION)
          .where('status', isEqualTo: 'active')
          .get();
      stats['medical_security_active'] = medicalSecurityActive.docs.length;

      // SOS security stats
      final sosSecurityAll = await _firestore
          .collection(SOS_SECURITY_COLLECTION)
          .get();
      stats['sos_security_total'] = sosSecurityAll.docs.length;

      final sosSecurityActive = await _firestore
          .collection(SOS_SECURITY_COLLECTION)
          .where('status', isEqualTo: 'active')
          .get();
      stats['sos_security_active'] = sosSecurityActive.docs.length;

      // Medical emergency stats
      final medicalEmergencyAll = await _firestore
          .collection(MEDICAL_EMERGENCY_COLLECTION)
          .get();
      stats['total_medical_emergencies'] = medicalEmergencyAll.docs.length;

      final medicalEmergencyActive = await _firestore
          .collection(MEDICAL_EMERGENCY_COLLECTION)
          .where('status', isEqualTo: 'active')
          .get();
      stats['active_medical_emergencies'] = medicalEmergencyActive.docs.length;

      // SOS alert stats
      final sosAlertAll = await _firestore
          .collection(SOS_ALERT_COLLECTION)
          .get();
      stats['total_sos_alerts'] = sosAlertAll.docs.length;

      final sosAlertActive = await _firestore
          .collection(SOS_ALERT_COLLECTION)
          .where('status', isEqualTo: 'active')
          .get();
      stats['active_sos_alerts'] = sosAlertActive.docs.length;

      return stats;
    } catch (e) {
      print('Error getting system stats: $e');
      return {};
    }
  }

  // Helper methods
  static String _getPriorityForType(String type) {
    switch (type) {
      case MEDICAL:
        return 'high';
      case SOS:
        return 'high';
      default:
        return 'medium';
    }
  }

  static String _getDescriptionForType(String type) {
    switch (type) {
      case MEDICAL:
        return 'Medical emergency reported - immediate assistance required';
      case SOS:
        return 'SOS emergency reported - immediate assistance required';
      default:
        return 'Emergency situation reported';
    }
  }

  static String _getTitleForType(String type) {
    switch (type) {
      case MEDICAL:
        return 'Medical Emergency';
      case SOS:
        return 'SOS Alert';
      default:
        return 'Emergency Alert';
    }
  }

  /// Calculate distance between two points using Haversine formula
  static double _calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    const double earthRadius = 6371; // Earth's radius in kilometers

    final double dLat = _degreesToRadians(lat2 - lat1);
    final double dLng = _degreesToRadians(lng2 - lng1);

    final double a = (dLat / 2).sin() * (dLat / 2).sin() +
        lat1.degreesToRadians().cos() * lat2.degreesToRadians().cos() *
            (dLng / 2).sin() * (dLng / 2).sin();

    final double c = 2 * (a.sqrt()).atan2((1 - a).sqrt());
    return earthRadius * c;
  }

  static double _degreesToRadians(double degrees) {
    return degrees * (3.141592653589793 / 180);
  }

  /// Test Firestore connection
  static Future<bool> testConnection() async {
    try {
      await _firestore
          .collection('test')
          .doc('connection_test')
          .set({
        'timestamp': FieldValue.serverTimestamp(),
        'test': true,
      });

      await _firestore
          .collection('test')
          .doc('connection_test')
          .delete();

      print('Firestore connection test successful');
      return true;
    } catch (e) {
      print('Firestore connection test failed: $e');
      return false;
    }
  }
}

// Extension to add degreesToRadians method to double
extension DoubleExtension on double {
  double degreesToRadians() => this * (3.141592653589793 / 180);
  double sin() => math.sin(this);
  double cos() => math.cos(this);
  double atan2(double other) => math.atan2(this, other);
  double sqrt() => math.sqrt(this);
}