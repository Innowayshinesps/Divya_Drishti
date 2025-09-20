import 'dart:ui';

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:location/location.dart'; // Add this import
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'package:flutter/material.dart';

class SecurityPersonnel {
  final String id;
  final double latitude;
  final double longitude;
  final String securityType;
  final String status;
  final String userId;

  SecurityPersonnel({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.securityType,
    required this.status,
    required this.userId,
  });

  factory SecurityPersonnel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return SecurityPersonnel(
      id: doc.id,
      latitude: (data['latitude'] as num).toDouble(),
      longitude: (data['longitude'] as num).toDouble(),
      securityType: data['security_type'] ?? 'unknown',
      status: data['status'] as String,
      userId: data['user_id'] as String,
    );
  }

  // Calculate distance from this security personnel to given coordinates
  double distanceToLocation(double targetLat, double targetLng) {
    return NotificationService._calculateDistance(latitude, longitude, targetLat, targetLng);
  }
}

class NotificationService {
  static DateTime? _appStartTime;
  static final Set<String> _processedAlerts = <String>{};
  static StreamSubscription<QuerySnapshot>? _medicalSubscription;
  static StreamSubscription<QuerySnapshot>? _sosSubscription;
  static Box? _securityBox;
  static Location _location = Location(); // Add location instance

  static Future<void> initialize() async {
    // Initialize Hive box for security data
    try {
      _securityBox = await Hive.openBox('security_data');
    } catch (e) {
      print('Error opening Hive box: $e');
    }

    // Record app start time
    _appStartTime = DateTime.now();

    // Initialize location service
    await _initializeLocationService();

    // Initialize Awesome Notifications
    await AwesomeNotifications().initialize(
      null, // App icon (null uses default)
      [
        NotificationChannel(
          channelKey: 'emergency_medical',
          channelName: 'Medical Emergency',
          channelDescription: 'Notifications for medical emergencies',
          defaultColor: Color(0xFFFF0000), // Red color
          ledColor: Colors.red,
          importance: NotificationImportance.Max,
          channelShowBadge: true,
          onlyAlertOnce: false,
          playSound: true,
          criticalAlerts: true,
        ),
        NotificationChannel(
          channelKey: 'emergency_sos',
          channelName: 'SOS Emergency',
          channelDescription: 'Notifications for SOS emergencies',
          defaultColor: Color(0xFFFF4500), // Orange red color
          ledColor: Colors.orange,
          importance: NotificationImportance.Max,
          channelShowBadge: true,
          onlyAlertOnce: false,
          playSound: true,
          criticalAlerts: true,
        ),
      ],
      debug: true,
    );

    // Request notification permissions
    await _requestNotificationPermissions();

    // Set up notification action listeners
    _setupNotificationListeners();

    // Start listening for new alerts after initialization
    _startListeningForNewAlerts();
  }

  // Initialize location service and request permissions
  static Future<void> _initializeLocationService() async {
    try {
      bool serviceEnabled = await _location.serviceEnabled();
      if (!serviceEnabled) {
        serviceEnabled = await _location.requestService();
        if (!serviceEnabled) {
          print('Location service is not enabled');
          return;
        }
      }

      PermissionStatus permissionGranted = await _location.hasPermission();
      if (permissionGranted == PermissionStatus.denied) {
        permissionGranted = await _location.requestPermission();
        if (permissionGranted != PermissionStatus.granted) {
          print('Location permission not granted');
          return;
        }
      }

      print('Location service initialized successfully');
    } catch (e) {
      print('Error initializing location service: $e');
    }
  }

  static Future<void> _requestNotificationPermissions() async {
    await AwesomeNotifications().isNotificationAllowed().then((isAllowed) async {
      if (!isAllowed) {
        await AwesomeNotifications().requestPermissionToSendNotifications();
      }
    });
  }

  static void _setupNotificationListeners() {
    // Listen for notification actions
    AwesomeNotifications().setListeners(
      onActionReceivedMethod: _onNotificationActionReceived,
      onNotificationCreatedMethod: _onNotificationCreated,
      onNotificationDisplayedMethod: _onNotificationDisplayed,
      onDismissActionReceivedMethod: _onNotificationDismissed,
    );
  }

  @pragma('vm:entry-point')
  static Future<void> _onNotificationActionReceived(ReceivedAction receivedAction) async {
    print('Notification action received: ${receivedAction.buttonKeyPressed}');

    if (receivedAction.buttonKeyPressed == 'OPEN_MAPS') {
      // Extract coordinates from the payload
      final payload = receivedAction.payload;
      if (payload != null && payload.containsKey('latitude') && payload.containsKey('longitude')) {
        final double destinationLat = double.parse(payload['latitude']!);
        final double destinationLng = double.parse(payload['longitude']!);
        print('Opening directions to emergency at: $destinationLat, $destinationLng');
        await _openDirectionsToEmergency(destinationLat, destinationLng);
      } else {
        print('No coordinates found in notification payload');
      }
    }
  }

  @pragma('vm:entry-point')
  static Future<void> _onNotificationCreated(ReceivedNotification receivedNotification) async {
    print('Notification created: ${receivedNotification.id}');
  }

  @pragma('vm:entry-point')
  static Future<void> _onNotificationDisplayed(ReceivedNotification receivedNotification) async {
    print('Notification displayed: ${receivedNotification.id}');
  }

  @pragma('vm:entry-point')
  static Future<void> _onNotificationDismissed(ReceivedAction receivedAction) async {
    print('Notification dismissed: ${receivedAction.id}');
  }

  // Modified method to open directions from current location to emergency
  static Future<void> _openDirectionsToEmergency(double destinationLat, double destinationLng) async {
    try {
      print('Getting current location for directions...');

      // Get current location
      LocationData? currentLocationData;
      try {
        currentLocationData = await _location.getLocation();
      } catch (e) {
        print('Could not get current location: $e');
        // Fallback to opening just the destination location
        await _openGoogleMaps(destinationLat, destinationLng);
        return;
      }

      if (currentLocationData?.latitude == null || currentLocationData?.longitude == null) {
        print('Unable to determine current location, opening destination only');
        await _openGoogleMaps(destinationLat, destinationLng);
        return;
      }

      final double currentLat = currentLocationData!.latitude!;
      final double currentLng = currentLocationData!.longitude!;

      print('Current location: $currentLat, $currentLng');
      print('Destination: $destinationLat, $destinationLng');

      // Calculate distance for user information
      final double distance = _calculateDistance(currentLat, currentLng, destinationLat, destinationLng);
      print('Distance to emergency: ${distance.toStringAsFixed(2)} km');

      // Try multiple URL formats for directions
      final List<String> directionsUrls = [
        // Google Maps navigation with origin and destination
        'google.navigation:q=$destinationLat,$destinationLng&origin=$currentLat,$currentLng',
        // Google Maps directions API URL
        'https://www.google.com/maps/dir/?api=1&origin=$currentLat,$currentLng&destination=$destinationLat,$destinationLng&travelmode=driving',
        // Alternative format
        'https://maps.google.com/maps?saddr=$currentLat,$currentLng&daddr=$destinationLat,$destinationLng',
        // Fallback to destination only
        'https://www.google.com/maps/search/?api=1&query=$destinationLat,$destinationLng',
      ];

      bool launched = false;
      for (String url in directionsUrls) {
        try {
          final Uri uri = Uri.parse(url);
          print('Trying to launch: $url');

          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
            launched = true;
            print('Successfully launched directions using: $url');
            break;
          }
        } catch (e) {
          print('Failed to launch $url: $e');
        }
      }

      if (!launched) {
        print('Could not open any maps application');
      }
    } catch (e) {
      print('Error in _openDirectionsToEmergency: $e');
      // Final fallback
      await _openGoogleMaps(destinationLat, destinationLng);
    }
  }

  // Keep the old method as fallback for destination-only navigation
  static Future<void> _openGoogleMaps(double latitude, double longitude) async {
    // First try to open in Google Maps app, then fallback to web
    final String googleMapsAppUrl = 'google.navigation:q=$latitude,$longitude';
    final String googleMapsWebUrl = 'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude';

    try {
      // Try to open Google Maps app first
      final Uri appUri = Uri.parse(googleMapsAppUrl);
      if (await canLaunchUrl(appUri)) {
        await launchUrl(appUri, mode: LaunchMode.externalApplication);
        print('Opened in Google Maps app');
        return;
      }

      // Fallback to web version
      final Uri webUri = Uri.parse(googleMapsWebUrl);
      if (await canLaunchUrl(webUri)) {
        await launchUrl(webUri, mode: LaunchMode.externalApplication);
        print('Opened in Google Maps web');
      } else {
        print('Could not launch Google Maps');
      }
    } catch (e) {
      print('Error launching Google Maps: $e');
      // Last resort: try web version
      try {
        final Uri webUri = Uri.parse(googleMapsWebUrl);
        await launchUrl(webUri, mode: LaunchMode.externalApplication);
      } catch (webError) {
        print('Error launching web version: $webError');
      }
    }
  }

  // Get the current user's security role from Hive
  static String? _getCurrentUserRole() {
    try {
      if (_securityBox != null) {
        return _securityBox!.get('security_role') as String?;
      }
    } catch (e) {
      print('Error getting security role from Hive: $e');
    }
    return null;
  }

  // Check if the current user should receive notifications for this alert type
  static bool _shouldReceiveNotification(String alertType) {
    final userRole = _getCurrentUserRole();

    if (userRole == null) {
      print('No security role found in Hive - user may not be registered as security');
      return false;
    }

    // Medical alerts go to medical security personnel only
    if (alertType == 'medical' && userRole == 'medical') {
      return true;
    }

    // SOS alerts go to SOS security personnel only
    if (alertType == 'sos' && userRole == 'sos') {
      return true;
    }

    return false;
  }

  static void _startListeningForNewAlerts() {
    if (_appStartTime == null) return;

    // Listen for new medical emergencies
    _medicalSubscription = FirebaseFirestore.instance
        .collection('medical_emergencies')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .listen((QuerySnapshot snapshot) {
      _processNewDocuments(snapshot, 'medical');
    });

    // Listen for new SOS alerts
    _sosSubscription = FirebaseFirestore.instance
        .collection('sos_alerts')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .listen((QuerySnapshot snapshot) {
      _processNewDocuments(snapshot, 'sos');
    });
  }

  static void _processNewDocuments(QuerySnapshot snapshot, String alertType) {
    if (_appStartTime == null) return;

    // Check if current user should receive notifications for this alert type
    if (!_shouldReceiveNotification(alertType)) {
      return;
    }

    for (var docChange in snapshot.docChanges) {
      // Only process added documents (new alerts)
      if (docChange.type == DocumentChangeType.added) {
        final doc = docChange.doc;
        final data = doc.data() as Map<String, dynamic>;
        final timestamp = data['timestamp'] as Timestamp?;

        if (timestamp != null) {
          final alertTime = timestamp.toDate();

          // Only show notification if:
          // 1. Alert was created after app started
          // 2. We haven't already processed this alert
          if (alertTime.isAfter(_appStartTime!) &&
              !_processedAlerts.contains(doc.id)) {

            _processedAlerts.add(doc.id);
            _showRoleBasedNotification(doc, data, alertType);
          }
        }
      }
    }
  }

  static Future<void> _showRoleBasedNotification(
      DocumentSnapshot doc,
      Map<String, dynamic> data,
      String alertType
      ) async {

    // Extract coordinates from the alert data - handle multiple possible formats
    double? alertLatitude;
    double? alertLongitude;

    // Try to get coordinates from different possible field structures
    if (data.containsKey('location')) {
      final location = data['location'];
      if (location is GeoPoint) {
        alertLatitude = location.latitude;
        alertLongitude = location.longitude;
      } else if (location is Map<String, dynamic>) {
        alertLatitude = location['latitude']?.toDouble();
        alertLongitude = location['longitude']?.toDouble();
      }
    } else {
      // Fallback to separate latitude/longitude fields
      alertLatitude = data['latitude']?.toDouble();
      alertLongitude = data['longitude']?.toDouble();
    }

    if (alertLatitude == null || alertLongitude == null) {
      print('Alert ${doc.id} missing location coordinates. Available fields: ${data.keys.toList()}');
      return;
    }

    print('Processing alert ${doc.id} at coordinates: $alertLatitude, $alertLongitude');

    final String title = _getNotificationTitle(alertType, data);
    final String body = _buildNotificationBody(data, alertType);
    final String userRole = _getCurrentUserRole() ?? 'unknown';

    // Add role-specific information and location info to the notification
    final roleBasedBody = '$body\n\nYou are receiving this as: ${userRole.toUpperCase()} Security Personnel\nLocation: ${alertLatitude.toStringAsFixed(6)}, ${alertLongitude.toStringAsFixed(6)}';

    await showEmergencyNotification(
      title: title,
      body: roleBasedBody,
      latitude: alertLatitude,
      longitude: alertLongitude,
      alertType: alertType,
      alertId: doc.id,
      userRole: userRole,
    );

    print('Notification sent to ${userRole} security personnel for ${alertType} alert at ${alertLatitude}, ${alertLongitude}');
  }

  static String _getNotificationTitle(String alertType, Map<String, dynamic> data) {
    if (alertType == 'medical') {
      return '🚨 Medical Emergency Alert';
    } else {
      return '🆘 SOS Emergency Alert';
    }
  }

  static String _buildNotificationBody(Map<String, dynamic> data, String alertType) {
    if (alertType == 'medical') {
      final description = data['description'] ?? 'Medical emergency reported';
      final severity = data['severity'] ?? 'Unknown severity';
      return 'Medical Emergency: $description\nSeverity: $severity\nImmediate assistance required!';
    } else {
      final description = data['description'] ?? 'SOS emergency reported';
      final additionalInfo = data['additional_info'] ?? '';
      String body = 'SOS Emergency: $description';
      if (additionalInfo.isNotEmpty) {
        body += '\nDetails: $additionalInfo';
      }
      body += '\nImmediate assistance required!';
      return body;
    }
  }

  // Calculate distance between two points using Haversine formula
  static double _calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    const double earthRadius = 6371; // Earth's radius in kilometers

    final double dLat = _degreesToRadians(lat2 - lat1);
    final double dLng = _degreesToRadians(lng2 - lng1);

    final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degreesToRadians(lat1)) * math.cos(_degreesToRadians(lat2)) *
            math.sin(dLng / 2) * math.sin(dLng / 2);

    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadius * c;
  }

  static double _degreesToRadians(double degrees) {
    return degrees * (math.pi / 180);
  }

  static Future<void> showEmergencyNotification({
    required String title,
    required String body,
    required double latitude,
    required double longitude,
    required String alertType,
    required String alertId,
    required String userRole,
  }) async {

    final String channelKey = alertType == 'medical' ? 'emergency_medical' : 'emergency_sos';
    final int notificationId = DateTime.now().millisecondsSinceEpoch.remainder(2147483647);

    // Ensure coordinates are properly formatted
    final String latString = latitude.toString();
    final String lngString = longitude.toString();

    print('Creating notification with coordinates: $latString, $lngString');

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: notificationId,
        channelKey: channelKey,
        title: title,
        body: body,
        notificationLayout: NotificationLayout.BigText,
        category: NotificationCategory.Alarm,
        wakeUpScreen: true,
        fullScreenIntent: true,
        criticalAlert: true,
        backgroundColor: alertType == 'medical' ? Colors.red : Colors.orange,
        payload: {
          'latitude': latString,
          'longitude': lngString,
          'alert_type': alertType,
          'alert_id': alertId,
          'user_role': userRole,
          'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        },
      ),
      actionButtons: [
        NotificationActionButton(
          key: 'OPEN_MAPS',
          label: 'Get Directions',
          actionType: ActionType.Default,
          color: Colors.blue,
        ),
      ],
    );
  }

  // Get the current user's security information from Hive
  static Map<String, dynamic>? getCurrentSecurityInfo() {
    try {
      if (_securityBox != null) {
        return {
          'role': _securityBox!.get('security_role'),
          'registration_date': _securityBox!.get('registration_date'),
          'is_active': _securityBox!.get('is_active'),
          'last_location': _securityBox!.get('last_location'),
        };
      }
    } catch (e) {
      print('Error getting security info from Hive: $e');
    }
    return null;
  }

  // Update security status in Hive
  static Future<void> updateSecurityStatus(bool isActive) async {
    try {
      if (_securityBox != null) {
        await _securityBox!.put('is_active', isActive);
        print('Security status updated to: $isActive');
      }
    } catch (e) {
      print('Error updating security status: $e');
    }
  }

  // Method to manually clear processed alerts (useful for testing)
  static void clearProcessedAlerts() {
    _processedAlerts.clear();
  }

  // Method to stop listening (call when app is disposed)
  static void dispose() {
    _medicalSubscription?.cancel();
    _sosSubscription?.cancel();
    _medicalSubscription = null;
    _sosSubscription = null;
    AwesomeNotifications().dispose();
  }

  // Reset app start time (useful when app resumes from background)
  static void resetAppStartTime() {
    _appStartTime = DateTime.now();
    _processedAlerts.clear();
  }

  // Helper method to test notifications with dynamic coordinates (for development)
  static Future<void> testNotification(String alertType, double testLat, double testLng) async {
    if (_shouldReceiveNotification(alertType)) {
      final testData = {
        'description': 'Test $alertType alert',
        'severity': 'high',
        'additional_info': 'This is a test notification with real coordinates',
        'latitude': testLat,
        'longitude': testLng,
      };

      // Create a mock document for testing
      final testDocRef = await FirebaseFirestore.instance.collection('test').add({});
      final testDoc = await testDocRef.get();

      await _showRoleBasedNotification(
        testDoc,
        testData,
        alertType,
      );

      // Clean up test document
      await testDocRef.delete();
    } else {
      print('Current user role does not match alert type: $alertType');
    }
  }

  // Get notification statistics
  static Map<String, dynamic> getNotificationStats() {
    final userInfo = getCurrentSecurityInfo();
    return {
      'processed_alerts_count': _processedAlerts.length,
      'user_role': userInfo?['role'] ?? 'Not registered',
      'is_active': userInfo?['is_active'] ?? false,
      'registration_date': userInfo?['registration_date'],
      'listening_medical': _medicalSubscription != null,
      'listening_sos': _sosSubscription != null,
      'app_start_time': _appStartTime?.toIso8601String(),
    };
  }

  // Check notification permissions
  static Future<bool> isNotificationAllowed() async {
    return await AwesomeNotifications().isNotificationAllowed();
  }

  // Open notification settings
  static Future<void> openNotificationSettings() async {
    await AwesomeNotifications().showNotificationConfigPage();
  }

  // Method to get current location (can be used by other parts of the app)
  static Future<LocationData?> getCurrentLocation() async {
    try {
      return await _location.getLocation();
    } catch (e) {
      print('Error getting current location: $e');
      return null;
    }
  }
}