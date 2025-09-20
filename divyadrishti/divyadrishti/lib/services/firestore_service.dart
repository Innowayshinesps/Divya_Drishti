import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as latlng;
import 'package:animations/animations.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../pages/google_maps_page.dart';

class FirestoreService {
  static Stream<QuerySnapshot> getMedicalEmergenciesStream() {
    return FirebaseFirestore.instance
        .collection('medical_emergencies')
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  static Stream<QuerySnapshot> getSOSAlertsStream() {
    return FirebaseFirestore.instance
        .collection('sos_alerts')
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  static Future<DocumentSnapshot?> getLatestEmergency() async {
    try {
      final medicalQuery = await FirebaseFirestore.instance
          .collection('medical_emergencies')
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      final sosQuery = await FirebaseFirestore.instance
          .collection('sos_alerts')
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      DocumentSnapshot? latestDoc;
      if (medicalQuery.docs.isNotEmpty && sosQuery.docs.isNotEmpty) {
        // Compare timestamps to get the most recent
        final medicalTimestamp = medicalQuery.docs.first.data() as Map<String, dynamic>;
        final sosTimestamp = sosQuery.docs.first.data() as Map<String, dynamic>;

        final medicalTime = medicalTimestamp['timestamp'] as Timestamp;
        final sosTime = sosTimestamp['timestamp'] as Timestamp;

        latestDoc = medicalTime.compareTo(sosTime) > 0
            ? medicalQuery.docs.first
            : sosQuery.docs.first;
      } else if (medicalQuery.docs.isNotEmpty) {
        latestDoc = medicalQuery.docs.first;
      } else if (sosQuery.docs.isNotEmpty) {
        latestDoc = sosQuery.docs.first;
      }

      return latestDoc;
    } catch (e) {
      print('Error getting latest emergency: $e');
      return null;
    }
  }

  // New method to get alerts created after a specific timestamp
  static Stream<QuerySnapshot> getMedicalEmergenciesAfter(DateTime timestamp) {
    return FirebaseFirestore.instance
        .collection('medical_emergencies')
        .where('timestamp', isGreaterThan: Timestamp.fromDate(timestamp))
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  static Stream<QuerySnapshot> getSOSAlertsAfter(DateTime timestamp) {
    return FirebaseFirestore.instance
        .collection('sos_alerts')
        .where('timestamp', isGreaterThan: Timestamp.fromDate(timestamp))
        .orderBy('timestamp', descending: true)
        .snapshots();
  }
}

class AlertData {
  final String id;
  final latlng.LatLng location;
  final String type; // 'medical' or 'sos'
  final String title;
  final String description;
  final DateTime timestamp;
  final Map<String, dynamic> rawData;

  AlertData({
    required this.id,
    required this.location,
    required this.type,
    required this.title,
    required this.description,
    required this.timestamp,
    required this.rawData,
  });

  factory AlertData.fromFirestore(DocumentSnapshot doc, String alertType) {
    final data = doc.data() as Map<String, dynamic>;

    // Extract location data - adjust field names based on your Firestore structure
    double latitude = 0.0;
    double longitude = 0.0;

    if (data.containsKey('location')) {
      if (data['location'] is GeoPoint) {
        final geoPoint = data['location'] as GeoPoint;
        latitude = geoPoint.latitude;
        longitude = geoPoint.longitude;
      } else if (data['location'] is Map) {
        final locationMap = data['location'] as Map<String, dynamic>;
        latitude = locationMap['latitude']?.toDouble() ?? 0.0;
        longitude = locationMap['longitude']?.toDouble() ?? 0.0;
      }
    } else {
      // Fallback to separate lat/lng fields
      latitude = data['latitude']?.toDouble() ?? 0.0;
      longitude = data['longitude']?.toDouble() ?? 0.0;
    }

    final timestamp = data['timestamp'] as Timestamp?;

    return AlertData(
      id: doc.id,
      location: latlng.LatLng(latitude, longitude),
      type: alertType,
      title: data['title']?.toString() ?? '${alertType == 'medical' ? 'Medical' : 'SOS'} Emergency',
      description: data['description']?.toString() ?? 'Emergency alert',
      timestamp: timestamp?.toDate() ?? DateTime.now(),
      rawData: data,
    );
  }
}

class SRMSatelliteView extends StatefulWidget {
  @override
  _SRMSatelliteViewState createState() => _SRMSatelliteViewState();
}

class _SRMSatelliteViewState extends State<SRMSatelliteView> {
  late MapController _mapController;
  List<AlertData> _alerts = [];

  // SRM University Kattankulathur coordinates and boundaries
  static const latlng.LatLng srmCenter = latlng.LatLng(12.8230, 80.0438);
  static const double srmNorthBound = 12.8350;
  static const double srmSouthBound = 12.8110;
  static const double srmEastBound = 80.0550;
  static const double srmWestBound = 80.0320;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _loadAlerts();
  }

  void _loadAlerts() {
    // Listen to medical emergencies
    FirestoreService.getMedicalEmergenciesStream().listen((snapshot) {
      _updateAlerts();
    });

    // Listen to SOS alerts
    FirestoreService.getSOSAlertsStream().listen((snapshot) {
      _updateAlerts();
    });
  }

  Future<void> _updateAlerts() async {
    try {
      final medicalSnapshot = await FirebaseFirestore.instance
          .collection('medical_emergencies')
          .get();

      final sosSnapshot = await FirebaseFirestore.instance
          .collection('sos_alerts')
          .get();

      List<AlertData> newAlerts = [];

      // Process medical emergencies
      for (var doc in medicalSnapshot.docs) {
        try {
          final alert = AlertData.fromFirestore(doc, 'medical');
          // Only add alerts that are within SRM bounds
          if (_isWithinSRMBounds(alert.location)) {
            newAlerts.add(alert);
          }
        } catch (e) {
          print('Error processing medical alert ${doc.id}: $e');
        }
      }

      // Process SOS alerts
      for (var doc in sosSnapshot.docs) {
        try {
          final alert = AlertData.fromFirestore(doc, 'sos');
          // Only add alerts that are within SRM bounds
          if (_isWithinSRMBounds(alert.location)) {
            newAlerts.add(alert);
          }
        } catch (e) {
          print('Error processing SOS alert ${doc.id}: $e');
        }
      }

      if (mounted) {
        setState(() {
          _alerts = newAlerts;
        });
      }
    } catch (e) {
      print('Error updating alerts: $e');
    }
  }

  bool _isWithinSRMBounds(latlng.LatLng location) {
    return location.latitude >= srmSouthBound &&
        location.latitude <= srmNorthBound &&
        location.longitude >= srmWestBound &&
        location.longitude <= srmEastBound;
  }

  List<Marker> _buildAlertMarkers() {
    return _alerts.map((alert) {
      return Marker(
        width: 50.0,
        height: 50.0,
        point: alert.location,
        child: GestureDetector(
          onTap: () => _showAlertDetails(alert),
          child: Container(
            decoration: BoxDecoration(
              color: alert.type == 'medical' ? Colors.red : Colors.orange,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Icon(
              alert.type == 'medical' ? Icons.local_hospital : Icons.warning,
              color: Colors.white,
              size: 24,
            ),
          ),
        ),
      );
    }).toList();
  }

  void _showAlertDetails(AlertData alert) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                alert.type == 'medical' ? Icons.local_hospital : Icons.warning,
                color: alert.type == 'medical' ? Colors.red : Colors.orange,
              ),
              SizedBox(width: 8),
              Expanded(child: Text(alert.title)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Type: ${alert.type == 'medical' ? 'Medical Emergency' : 'SOS Alert'}',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text('Description: ${alert.description}'),
              SizedBox(height: 8),
              Text('Time: ${alert.timestamp.toString().split('.')[0]}'),
              SizedBox(height: 8),
              Text('Location: ${alert.location.latitude.toStringAsFixed(4)}, ${alert.location.longitude.toStringAsFixed(4)}'),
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
                _mapController.move(alert.location, 18.0);
              },
              child: Text('Go to Location'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: srmCenter,
              initialZoom: 16.0,
              minZoom: 14.0,
              maxZoom: 19.0,
              // Create bounds for SRM University
              cameraConstraint: CameraConstraint.contain(
                bounds: LatLngBounds(
                  const latlng.LatLng(srmSouthBound, srmWestBound),
                  const latlng.LatLng(srmNorthBound, srmEastBound),
                ),
              ),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all,
              ),
              onPositionChanged: (position, hasGesture) {
                // Additional bounds checking if needed
                if (position.center!.latitude > srmNorthBound ||
                    position.center!.latitude < srmSouthBound ||
                    position.center!.longitude > srmEastBound ||
                    position.center!.longitude < srmWestBound) {
                  _mapController.move(srmCenter, position.zoom!);
                }
              },
            ),
            children: [
              // Satellite tile layer
              TileLayer(
                urlTemplate: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                userAgentPackageName: 'com.example.srm_maps',
                maxZoom: 19,
              ),
              // SRM University marker
              MarkerLayer(
                markers: [
                  Marker(
                    width: 40.0,
                    height: 40.0,
                    point: srmCenter,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: Icon(
                        Icons.school,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
              // Alert markers
              MarkerLayer(
                markers: _buildAlertMarkers(),
              ),
            ],
          ),
          // App title overlay
          Positioned(
            top: MediaQuery.of(context).padding.top + 20,
            left: 20,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'SRM University - Satellite View',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          // Alert count overlay
          Positioned(
            top: MediaQuery.of(context).padding.top + 70,
            left: 20,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _alerts.isEmpty ? Colors.green.withOpacity(0.8) : Colors.red.withOpacity(0.8),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _alerts.isEmpty ? Icons.check_circle : Icons.warning,
                    color: Colors.white,
                    size: 16,
                  ),
                  SizedBox(width: 4),
                  Text(
                    '${_alerts.length} Active Alerts',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Legend
          Positioned(
            bottom: 100,
            left: 20,
            child: Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Legend:',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.local_hospital, color: Colors.white, size: 10),
                      ),
                      SizedBox(width: 6),
                      Text('Medical Emergency',
                          style: TextStyle(color: Colors.white, fontSize: 10)),
                    ],
                  ),
                  SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: Colors.orange,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.warning, color: Colors.white, size: 10),
                      ),
                      SizedBox(width: 6),
                      Text('SOS Alert',
                          style: TextStyle(color: Colors.white, fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Circular arrow button (right-center)
          Positioned(
            right: 20,
            top: MediaQuery.of(context).size.height * 0.5 - 30,
            child: OpenContainer(
              closedElevation: 8,
              closedShape: CircleBorder(),
              closedColor: Colors.blue,
              openColor: Colors.white,
              transitionType: ContainerTransitionType.fadeThrough,
              transitionDuration: Duration(milliseconds: 800),
              closedBuilder: (context, openContainer) {
                return Container(
                  width: 60,
                  height: 60,
                  child: Icon(
                    Icons.arrow_forward,
                    color: Colors.white,
                    size: 28,
                  ),
                );
              },
              openBuilder: (context, closeContainer) {
                return GoogleMapsPage(onClose: closeContainer);
              },
            ),
          ),
        ],
      ),
    );
  }
}