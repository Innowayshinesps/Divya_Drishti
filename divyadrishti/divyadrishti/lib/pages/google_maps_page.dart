import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmap;
import 'package:location/location.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:math' as math;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import '../services/firestore_service.dart';

class GoogleMapsPage extends StatefulWidget {
  final VoidCallback? onClose;

  const GoogleMapsPage({Key? key, this.onClose}) : super(key: key);

  @override
  _GoogleMapsPageState createState() => _GoogleMapsPageState();
}

class _GoogleMapsPageState extends State<GoogleMapsPage> with TickerProviderStateMixin {
  gmap.GoogleMapController? _mapController;
  Location _location = Location();

  static String get _googleMapsApiKey => dotenv.env['GOOGLE_MAPS_API_KEY'] ?? '';

  // Map data
  Set<gmap.Marker> _markers = {};
  Set<gmap.Polyline> _polylines = {};
  Set<gmap.Circle> _userLocationCircles = {};

  // Emergency data tracking
  Map<String, gmap.LatLng> _emergencyLocations = {};
  StreamSubscription<QuerySnapshot>? _medicalEmergencySubscription;
  StreamSubscription<QuerySnapshot>? _sosEmergencySubscription;

  // Crowd monitoring data
  Map<String, gmap.LatLng> _userLocations = {};
  StreamSubscription<QuerySnapshot>? _userLocationsSubscription;
  bool _showCrowdData = true;
  int _totalUsers = 0;

  // Selected points for route
  gmap.LatLng? _startPoint;
  gmap.LatLng? _endPoint;
  gmap.LatLng? _latestEmergencyLocation;
  bool _isSelectingPoints = false;

  // Emergency tracking
  String? _latestEmergencyType;
  String? _latestEmergencyId;
  DateTime? _latestEmergencyTime;

  // Track page start time to avoid processing old alerts
  DateTime? _pageStartTime;
  Set<String> _processedAlertIds = <String>{};

  // Animation controller for pulsing effect
  late AnimationController _pulseAnimationController;
  late Animation<double> _pulseAnimation;

  // Default location (SMVEC University or fallback to NYC)
  static const gmap.CameraPosition _initialCameraPosition = gmap.CameraPosition(
    target: gmap.LatLng(11.914704965275506, 79.63451253566937), // SMVEC University coordinates
    zoom: 16,
  );

  @override
  void initState() {
    super.initState();
    _pageStartTime = DateTime.now();
    _initializePulseAnimation();
    _initializeLocation();
    _setupFirestoreListeners();
    _setupFCM();
    _setupUserLocationsListener();
  }

  void _initializePulseAnimation() {
    _pulseAnimationController = AnimationController(
      duration: Duration(seconds: 2),
      vsync: this,
    );

    _pulseAnimation = Tween<double>(
      begin: 0.8,
      end: 1.2,
    ).animate(CurvedAnimation(
      parent: _pulseAnimationController,
      curve: Curves.easeInOut,
    ));

    _pulseAnimationController.repeat(reverse: true);
  }

  void _setupUserLocationsListener() {
    _userLocationsSubscription = FirebaseFirestore.instance
        .collection('user_locations')
        .snapshots()
        .listen(
          (QuerySnapshot snapshot) {
        _handleUserLocationsUpdate(snapshot);
      },
      onError: (error) {
        _showMessage("Error listening to user locations: $error");
        print("User Locations Listener Error: $error");
      },
    );
  }

  void _handleUserLocationsUpdate(QuerySnapshot snapshot) {
    if (!_showCrowdData) return;

    Map<String, gmap.LatLng> newUserLocations = {};
    Set<gmap.Circle> newUserCircles = {};

    print('Processing ${snapshot.docs.length} documents from user_locations');

    for (var doc in snapshot.docs) {
      final data = doc.data() as Map<String, dynamic>?;
      if (data != null) {
        print('Document ${doc.id}: $data');

        if (data.containsKey('latitude') && data.containsKey('longitude')) {
          final latValue = data['latitude'];
          final lngValue = data['longitude'];

          // Handle different number types that might come from Firestore
          double? lat;
          double? lng;

          try {
            if (latValue is num) lat = latValue.toDouble();
            if (lngValue is num) lng = lngValue.toDouble();
          } catch (e) {
            print('Error converting coordinates for ${doc.id}: $e');
            continue;
          }

          if (lat != null && lng != null && lat.isFinite && lng.isFinite) {
            final userId = doc.id;
            final position = gmap.LatLng(lat, lng);

            print('Valid position for $userId: $lat, $lng');
            newUserLocations[userId] = position;

            // Create blue dot circle for each user
            final circle = gmap.Circle(
              circleId: gmap.CircleId('user_$userId'),
              center: position,
              radius: 5, // Slightly larger radius for better visibility
              fillColor: Colors.blue.withOpacity(0.8),
              strokeColor: Colors.blue,
              strokeWidth: 2,
            );
            newUserCircles.add(circle);
          } else {
            print('Invalid coordinates for ${doc.id}: lat=$lat, lng=$lng');
          }
        } else {
          print('Missing latitude/longitude fields in document ${doc.id}');
        }
      } else {
        print('Document ${doc.id} has null data');
      }
    }

    setState(() {
      _userLocations = newUserLocations;
      _userLocationCircles = newUserCircles;
      _totalUsers = newUserLocations.length;
    });

    print('Updated ${newUserLocations.length} user locations with ${newUserCircles.length} circles');
  }

  void _toggleCrowdData() {
    setState(() {
      _showCrowdData = !_showCrowdData;
    });

    if (!_showCrowdData) {
      setState(() {
        _userLocationCircles.clear();
      });
    } else {
      // Trigger a refresh of user locations
      _setupUserLocationsListener();
    }

    _showMessage(_showCrowdData ? 'Crowd data shown' : 'Crowd data hidden');
  }

  void _focusOnCrowdDensity() {
    if (_userLocations.isEmpty) {
      _showMessage('No user locations available');
      return;
    }

    // Calculate bounds for all user locations
    double minLat = _userLocations.values.first.latitude;
    double maxLat = _userLocations.values.first.latitude;
    double minLng = _userLocations.values.first.longitude;
    double maxLng = _userLocations.values.first.longitude;

    for (final position in _userLocations.values) {
      minLat = math.min(minLat, position.latitude);
      maxLat = math.max(maxLat, position.latitude);
      minLng = math.min(minLng, position.longitude);
      maxLng = math.max(maxLng, position.longitude);
    }

    final bounds = gmap.LatLngBounds(
      southwest: gmap.LatLng(minLat - 0.001, minLng - 0.001),
      northeast: gmap.LatLng(maxLat + 0.001, maxLng + 0.001),
    );

    _mapController?.animateCamera(
      gmap.CameraUpdate.newLatLngBounds(bounds, 50.0),
    );

    _showMessage('Focused on crowd density area ($_totalUsers users)');
  }

  void _showCrowdStatistics() {
    if (_userLocations.isEmpty) {
      _showMessage('No crowd data available');
      return;
    }

    // Calculate detailed statistics
    Map<String, List<String>> duplicateLocations = {};
    Map<String, int> densityAreas = {};

    // Check for duplicate coordinates with higher precision
    for (final entry in _userLocations.entries) {
      final coordKey = '${entry.value.latitude.toStringAsFixed(8)},${entry.value.longitude.toStringAsFixed(8)}';

      if (!duplicateLocations.containsKey(coordKey)) {
        duplicateLocations[coordKey] = [];
      }
      duplicateLocations[coordKey]!.add(entry.key);
    }

    // Simple grid-based density calculation
    for (final position in _userLocations.values) {
      final gridX = (position.latitude * 1000).floor();
      final gridY = (position.longitude * 1000).floor();
      final gridKey = '$gridX,$gridY';
      densityAreas[gridKey] = (densityAreas[gridKey] ?? 0) + 1;
    }

    final maxDensity = densityAreas.values.isNotEmpty
        ? densityAreas.values.reduce(math.max)
        : 0;

    // Count exact overlapping locations
    int exactOverlaps = 0;
    int visibleDots = 0;
    for (var users in duplicateLocations.values) {
      if (users.length > 1) {
        exactOverlaps += users.length;
        visibleDots += 1;
      } else {
        visibleDots += 1;
      }
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Crowd Analysis'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Total Users: $_totalUsers'),
              Text('Visible Dots: $visibleDots'),
              Text('Unique Coordinates: ${duplicateLocations.length}'),
              if (exactOverlaps > 0) ...[
                SizedBox(height: 8),
                Text('Overlapping Users: $exactOverlaps',
                    style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                Text('This explains fewer visible dots than total users'),
              ],
              SizedBox(height: 8),
              Text('Grid Areas: ${densityAreas.length}'),
              Text('Max Density: $maxDensity users per area'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Close'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _focusOnCrowdDensity();
            },
            child: Text('Focus on Crowd'),
          ),
        ],
      ),
    );
  }

  void _setupFirestoreListeners() {
    print('Setting up Firestore listeners for emergency data...');

    // Listen to medical emergencies
    _medicalEmergencySubscription = FirebaseFirestore.instance
        .collection('medical_emergencies')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .listen(
          (snapshot) => _handleEmergencySnapshot(snapshot, 'medical'),
      onError: (error) {
        _showMessage("Error listening to medical emergencies: $error");
        print("Medical Emergencies Listener Error: $error");
      },
    );

    // Listen to SOS alerts
    _sosEmergencySubscription = FirebaseFirestore.instance
        .collection('sos_alerts')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .listen(
          (snapshot) => _handleEmergencySnapshot(snapshot, 'sos'),
      onError: (error) {
        _showMessage("Error listening to SOS alerts: $error");
        print("SOS Alerts Listener Error: $error");
      },
    );
  }

  void _handleEmergencySnapshot(QuerySnapshot snapshot, String emergencyType) {
    if (snapshot.docs.isEmpty || _pageStartTime == null) return;

    print('Processing ${snapshot.docs.length} ${emergencyType} documents');

    for (var change in snapshot.docChanges) {
      if (change.type == DocumentChangeType.added) {
        final doc = change.doc;
        final data = doc.data() as Map<String, dynamic>?;

        if (data != null) {
          print('Processing ${emergencyType} alert ${doc.id}: $data');

          // Extract coordinates from different possible formats
          double? latitude;
          double? longitude;

          // Try different location field structures
          if (data.containsKey('location')) {
            final location = data['location'];
            if (location is GeoPoint) {
              latitude = location.latitude;
              longitude = location.longitude;
            } else if (location is Map<String, dynamic>) {
              latitude = location['latitude']?.toDouble();
              longitude = location['longitude']?.toDouble();
            }
          } else {
            // Fallback to separate latitude/longitude fields
            latitude = data['latitude']?.toDouble();
            longitude = data['longitude']?.toDouble();
          }

          if (latitude != null && longitude != null) {
            final alertPosition = gmap.LatLng(latitude, longitude);

            // Check if this is a new alert created after the page opened
            final timestamp = data['timestamp'] as Timestamp?;
            bool isNewAlert = false;

            if (timestamp != null) {
              final alertTime = timestamp.toDate();
              isNewAlert = alertTime.isAfter(_pageStartTime!) &&
                  !_processedAlertIds.contains(doc.id);

              if (isNewAlert) {
                _processedAlertIds.add(doc.id);
                print('New ${emergencyType} alert detected: ${doc.id} at $latitude, $longitude');
              }
            }

            // Update emergency tracking
            setState(() {
              _emergencyLocations[doc.id] = alertPosition;
              _latestEmergencyLocation = alertPosition;
              _latestEmergencyType = emergencyType;
              _latestEmergencyId = doc.id;
              if (timestamp != null) {
                _latestEmergencyTime = timestamp.toDate();
              }
            });

            // Add or update marker on map
            _addEmergencyMarker(alertPosition, doc.id, emergencyType, data);

            // For new alerts, animate to location and show message
            if (isNewAlert) {
              _mapController?.animateCamera(
                gmap.CameraUpdate.newLatLngZoom(alertPosition, 17),
              );

              final description = data['description'] ?? 'Emergency reported';
              _showMessage('NEW ${emergencyType.toUpperCase()} ALERT: $description');
            }
          } else {
            print('Missing coordinates in ${emergencyType} alert ${doc.id}. Available fields: ${data.keys.toList()}');
          }
        }
      }
    }
  }

  void _addEmergencyMarker(gmap.LatLng position, String docId, String type, Map<String, dynamic> data) {
    final markerId = 'emergency_${type}_$docId';
    final isSOSAlert = type == 'sos';

    // Get additional info for marker
    final description = data['description'] ?? '${isSOSAlert ? 'SOS' : 'Medical'} Emergency';
    final severity = data['severity'] ?? '';
    final additionalInfo = data['additional_info'] ?? '';

    String snippet = 'Tap for directions';
    if (severity.isNotEmpty) {
      snippet = 'Severity: $severity • Tap for directions';
    }

    final marker = gmap.Marker(
      markerId: gmap.MarkerId(markerId),
      position: position,
      infoWindow: gmap.InfoWindow(
        title: isSOSAlert ? '🆘 SOS Alert!' : '🚨 Medical Emergency!',
        snippet: snippet,
        onTap: () => _launchDirectionsToEmergency(position),
      ),
      icon: gmap.BitmapDescriptor.defaultMarkerWithHue(
        isSOSAlert ? gmap.BitmapDescriptor.hueRed : gmap.BitmapDescriptor.hueOrange,
      ),
      onTap: () => _showEmergencyDetails(docId, type, data, position),
    );

    setState(() {
      _markers.add(marker);
    });

    print('Added ${type} marker at ${position.latitude}, ${position.longitude}');
  }

  void _showEmergencyDetails(String docId, String type, Map<String, dynamic> data, gmap.LatLng position) {
    final isSOSAlert = type == 'sos';
    final description = data['description'] ?? 'No description';
    final severity = data['severity'] ?? 'Unknown';
    final additionalInfo = data['additional_info'] ?? '';
    final timestamp = data['timestamp'] as Timestamp?;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(
              isSOSAlert ? Icons.warning : Icons.local_hospital,
              color: isSOSAlert ? Colors.red : Colors.orange,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(isSOSAlert ? 'SOS Alert Details' : 'Medical Emergency Details'),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Description: $description'),
            if (!isSOSAlert && severity.isNotEmpty) ...[
              SizedBox(height: 4),
              Text('Severity: $severity',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: severity.toLowerCase().contains('high') ? Colors.red : Colors.orange
                  )),
            ],
            if (additionalInfo.isNotEmpty) ...[
              SizedBox(height: 4),
              Text('Additional Info: $additionalInfo'),
            ],
            SizedBox(height: 8),
            Text('Location: ${position.latitude.toStringAsFixed(6)}, ${position.longitude.toStringAsFixed(6)}'),
            if (timestamp != null) ...[
              SizedBox(height: 4),
              Text('Time: ${timestamp.toDate().toString().split('.')[0]}'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Close'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              _launchDirectionsToEmergency(position);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
            ),
            child: Text('Get Directions'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchDirectionsToEmergency([gmap.LatLng? specificLocation]) async {
    final targetLocation = specificLocation ?? _latestEmergencyLocation;

    if (targetLocation == null) {
      _showMessage('No emergency location available for directions');
      return;
    }

    LocationData? currentLocationData;
    try {
      currentLocationData = await _location.getLocation();
    } catch (e) {
      _showMessage('Could not get current location: $e');
      return;
    }

    if (currentLocationData?.latitude == null || currentLocationData?.longitude == null) {
      _showMessage('Unable to determine current location');
      return;
    }

    final originLat = currentLocationData!.latitude!;
    final originLng = currentLocationData!.longitude!;
    final destinationLat = targetLocation.latitude;
    final destinationLng = targetLocation.longitude;

    // Try multiple URL formats for better compatibility
    final List<String> mapUrls = [
      // Google Maps app navigation URL
      'google.navigation:q=$destinationLat,$destinationLng',
      // Google Maps with directions
      'https://www.google.com/maps/dir/?api=1&origin=$originLat,$originLng&destination=$destinationLat,$destinationLng&travelmode=driving',
      // Simple Google Maps URL
      'https://www.google.com/maps/search/?api=1&query=$destinationLat,$destinationLng',
    ];

    bool launched = false;
    for (String url in mapUrls) {
      try {
        final Uri uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          launched = true;
          print('Launched directions using: $url');
          break;
        }
      } catch (e) {
        print('Failed to launch $url: $e');
      }
    }

    if (!launched) {
      _showMessage('Could not open maps application');
    } else {
      _showMessage('Opening directions to emergency location');
    }
  }

  Future<void> _seeCurrentLocation() async {
    if (_latestEmergencyLocation != null) {
      // Use the already tracked latest emergency
      _mapController?.animateCamera(
        gmap.CameraUpdate.newLatLngZoom(_latestEmergencyLocation!, 17),
      );

      final timeAgo = _latestEmergencyTime != null
          ? _getTimeAgo(_latestEmergencyTime!)
          : 'recently';

      _showMessage('Showing latest ${_latestEmergencyType ?? 'emergency'} location ($timeAgo)');
      return;
    }

    // Fallback: Query Firestore for latest emergency
    try {
      final latestDoc = await FirestoreService.getLatestEmergency();

      if (latestDoc == null) {
        _showMessage('No emergency locations found in database');
        return;
      }

      final data = latestDoc.data() as Map<String, dynamic>;

      // Extract coordinates using the same logic as in _handleEmergencySnapshot
      double? latitude;
      double? longitude;

      if (data.containsKey('location')) {
        final location = data['location'];
        if (location is GeoPoint) {
          latitude = location.latitude;
          longitude = location.longitude;
        } else if (location is Map<String, dynamic>) {
          latitude = location['latitude']?.toDouble();
          longitude = location['longitude']?.toDouble();
        }
      } else {
        latitude = data['latitude']?.toDouble();
        longitude = data['longitude']?.toDouble();
      }

      if (latitude == null || longitude == null) {
        _showMessage('Invalid location data in emergency record');
        return;
      }

      final alertPosition = gmap.LatLng(latitude, longitude);
      final collectionType = latestDoc.reference.parent.id == 'medical_emergencies' ? 'medical' : 'sos';

      setState(() {
        _latestEmergencyLocation = alertPosition;
        _latestEmergencyType = collectionType;
        _latestEmergencyId = latestDoc.id;
      });

      // Add marker if not already present
      _addEmergencyMarker(alertPosition, latestDoc.id, collectionType, data);

      // Center map on the location
      _mapController?.animateCamera(
        gmap.CameraUpdate.newLatLngZoom(alertPosition, 17),
      );

      _showMessage('Showing latest emergency location');
    } catch (e) {
      _showMessage('Error fetching latest emergency: $e');
      print('Error in _seeCurrentLocation: $e');
    }
  }

  String _getTimeAgo(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inMinutes < 1) {
      return 'just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else {
      return '${difference.inDays}d ago';
    }
  }

  void _setupFCM() async {
    FirebaseMessaging messaging = FirebaseMessaging.instance;

    NotificationSettings settings = await messaging.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );

    print('User granted permission: ${settings.authorizationStatus}');

    String? token = await messaging.getToken();
    print("FCM Token: $token");

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      print('Got a message whilst in the foreground!');
      print('Message data: ${message.data}');

      if (message.notification != null) {
        print('Message also contained a notification: ${message.notification?.title}');
        _showMessage('FCM Notification: ${message.notification?.title ?? ''} - ${message.notification?.body ?? ''}');
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      print('Message opened app from background: ${message.data}');
    });

    await messaging.subscribeToTopic('alerts');
    _showMessage('Subscribed to alerts topic');
  }

  Future<void> _initializeLocation() async {
    await _requestLocationPermission();
  }

  Future<void> _requestLocationPermission() async {
    bool serviceEnabled;
    PermissionStatus permissionGranted;

    serviceEnabled = await _location.serviceEnabled();
    if (!serviceEnabled) {
      serviceEnabled = await _location.requestService();
      if (!serviceEnabled) {
        _showMessage('Location service is disabled');
        return;
      }
    }

    permissionGranted = await _location.hasPermission();
    if (permissionGranted == PermissionStatus.denied) {
      permissionGranted = await _location.requestPermission();
      if (permissionGranted != PermissionStatus.granted) {
        _showMessage('Location permission denied');
        return;
      }
    }
  }

  void _onMapCreated(gmap.GoogleMapController controller) {
    _mapController = controller;
  }

  void _onMapTapped(gmap.LatLng position) {
    if (_isSelectingPoints) {
      _handlePointSelection(position);
    }
  }

  void _handlePointSelection(gmap.LatLng position) {
    if (_startPoint == null) {
      _startPoint = position;
      _showMessage('Start point selected. Tap to select end point.');
    } else if (_endPoint == null) {
      _endPoint = position;
      _drawRoute();
      _isSelectingPoints = false;
    }
  }

  Future<void> _drawRoute() async {
    if (_startPoint == null || _endPoint == null) return;

    try {
      _showMessage('Drawing route...');
      print('Drawing route from $_startPoint to $_endPoint');

      final String url = 'https://routes.googleapis.com/directions/v2:computeRoutes';

      final Map<String, dynamic> requestBody = {
        "origin": {
          "location": {
            "latLng": {
              "latitude": _startPoint!.latitude,
              "longitude": _startPoint!.longitude
            }
          }
        },
        "destination": {
          "location": {
            "latLng": {
              "latitude": _endPoint!.latitude,
              "longitude": _endPoint!.longitude
            }
          }
        },
        "travelMode": "DRIVE",
        "routingPreference": "TRAFFIC_AWARE",
        "computeAlternativeRoutes": false,
        "routeModifiers": {
          "avoidTolls": false,
          "avoidHighways": false,
          "avoidFerries": false
        },
        "languageCode": "en-US",
        "units": "IMPERIAL"
      };

      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': _googleMapsApiKey,
          'X-Goog-FieldMask': 'routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline,routes.legs.steps'
        },
        body: json.encode(requestBody),
      );

      print('Response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final route = data['routes'][0];
          final encodedPolyline = route['polyline']['encodedPolyline'];
          final polylinePoints = _decodePolyline(encodedPolyline);

          print('Decoded ${polylinePoints.length} polyline points');

          final polyline = gmap.Polyline(
            polylineId: gmap.PolylineId('route'),
            points: polylinePoints,
            color: Colors.blue,
            width: 5,
            patterns: [],
          );

          setState(() {
            _polylines.clear();
            _polylines.add(polyline);
          });

          final duration = route['duration'];
          final distanceMeters = route['distanceMeters'];

          int totalSeconds = int.parse(duration.replaceAll('s', ''));
          int hours = totalSeconds ~/ 3600;
          int minutes = (totalSeconds % 3600) ~/ 60;
          String durationText = '';
          if (hours > 0) {
            durationText += '${hours}h ';
          }
          durationText += '${minutes}min';

          double distanceKm = distanceMeters / 1000;
          String distanceText = '${distanceKm.toStringAsFixed(1)} km';

          _showMessage('Route created! Distance: $distanceText, Duration: $durationText');
          _fitMarkersInView();
        } else {
          _showMessage('No route found');
        }
      } else {
        _showMessage('Failed to get directions: ${response.statusCode}');
      }
    } catch (e) {
      _showMessage('Error creating route: $e');
    }
  }

  List<gmap.LatLng> _decodePolyline(String encoded) {
    List<gmap.LatLng> polylineCoordinates = [];
    int index = 0;
    int len = encoded.length;
    int lat = 0;
    int lng = 0;

    while (index < len) {
      int b;
      int shift = 0;
      int result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      polylineCoordinates.add(gmap.LatLng(lat / 1E5, lng / 1E5));
    }
    return polylineCoordinates;
  }

  void _fitMarkersInView() {
    if (_startPoint != null && _endPoint != null && _mapController != null) {
      double minLat = math.min(_startPoint!.latitude, _endPoint!.latitude);
      double maxLat = math.max(_startPoint!.latitude, _endPoint!.latitude);
      double minLng = math.min(_startPoint!.longitude, _endPoint!.longitude);
      double maxLng = math.max(_startPoint!.longitude, _endPoint!.longitude);

      gmap.LatLngBounds bounds = gmap.LatLngBounds(
        southwest: gmap.LatLng(minLat, minLng),
        northeast: gmap.LatLng(maxLat, maxLng),
      );

      _mapController!.animateCamera(
        gmap.CameraUpdate.newLatLngBounds(bounds, 100.0),
      );
    }
  }

  Future<void> _getCurrentLocation() async {
    try {
      final locationData = await _location.getLocation();
      final currentPosition = gmap.LatLng(locationData.latitude!, locationData.longitude!);

      _mapController?.animateCamera(
        gmap.CameraUpdate.newCameraPosition(
          gmap.CameraPosition(target: currentPosition, zoom: 15),
        ),
      );

      _showMessage('Showing current location');
    } catch (e) {
      _showMessage('Error getting current location: $e');
    }
  }

  void _startRouteSelection() {
    _clearRouteData();
    setState(() {
      _isSelectingPoints = true;
    });
    _showMessage('Tap on the map to select start point');
  }

  void _clearAll() {
    setState(() {
      _markers.clear();
      _userLocationCircles.clear();
      _polylines.clear();
      _startPoint = null;
      _endPoint = null;
      _isSelectingPoints = false;
      _emergencyLocations.clear();
    });
    _showMessage('Map cleared');
  }

  void _clearRouteData() {
    setState(() {
      _polylines.clear();
      _markers.removeWhere((marker) =>
      marker.markerId.value == 'start_point' ||
          marker.markerId.value == 'end_point');
      _startPoint = null;
      _endPoint = null;
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void dispose() {
    // Clean up when leaving the page
    _processedAlertIds.clear();
    _pulseAnimationController.dispose();
    _userLocationsSubscription?.cancel();
    _medicalEmergencySubscription?.cancel();
    _sosEmergencySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('DIVYA DRISHTI'),
            if (_latestEmergencyLocation != null)
              Text(
                '${_emergencyLocations.length} Emergency Alert${_emergencyLocations.length != 1 ? 's' : ''}',
                style: TextStyle(fontSize: 12, color: Colors.red),
              ),
          ],
        ),
        elevation: 2,
        leading: IconButton(
          icon: Icon(Icons.arrow_back),
          onPressed: widget.onClose,
        ),
        actions: [
          IconButton(
            icon: Icon(_showCrowdData ? Icons.visibility : Icons.visibility_off),
            onPressed: _toggleCrowdData,
            tooltip: _showCrowdData ? 'Hide Crowd Data' : 'Show Crowd Data',
          ),
          if (_latestEmergencyLocation != null)
            IconButton(
              icon: Icon(Icons.emergency, color: Colors.red),
              onPressed: _seeCurrentLocation,
              tooltip: 'Go to Latest Emergency',
            ),
        ],
      ),
      body: Stack(
        children: [
          gmap.GoogleMap(
            mapType: gmap.MapType.normal,
            initialCameraPosition: _initialCameraPosition,
            onMapCreated: _onMapCreated,
            onTap: _onMapTapped,
            markers: _markers,
            polylines: _polylines,
            circles: _userLocationCircles,
            myLocationEnabled: true,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: true,
            compassEnabled: true,
            mapToolbarEnabled: false,
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (_latestEmergencyLocation != null)
            FloatingActionButton(
              heroTag: "emergency_directions",
              onPressed: () => _launchDirectionsToEmergency(),
              child: Icon(Icons.directions),
              backgroundColor: Colors.red,
              mini: true,
              tooltip: 'Directions to Emergency',
            ),
          SizedBox(height: 8),
          FloatingActionButton(
            heroTag: "current_location",
            onPressed: _getCurrentLocation,
            child: Icon(Icons.my_location),
            backgroundColor: Colors.orange,
            mini: true,
          ),
          SizedBox(height: 8),
          FloatingActionButton(
            heroTag: "clear",
            onPressed: _clearAll,
            child: Icon(Icons.clear_all),
            backgroundColor: Colors.red,
            mini: true,
          ),
        ],
      ),
    );
  }
}