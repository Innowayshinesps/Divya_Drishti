import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as latlng;
import 'package:animations/animations.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'google_maps_page.dart';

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
  final String type;
  final String title;
  final String description;
  final DateTime timestamp;
  final String? locationName;
  final String? userId;
  final String? buttonName;
  final double? accuracy;
  final Map<String, dynamic> rawData;

  AlertData({
    required this.id,
    required this.location,
    required this.type,
    required this.title,
    required this.description,
    required this.timestamp,
    this.locationName,
    this.userId,
    this.buttonName,
    this.accuracy,
    required this.rawData,
  });

  factory AlertData.fromFirestore(DocumentSnapshot doc, String alertType) {
    final data = doc.data() as Map<String, dynamic>;

    print('Processing ${alertType} alert ${doc.id}: $data');

    double latitude = 0.0;
    double longitude = 0.0;

    if (data.containsKey('latitude') && data.containsKey('longitude')) {
      latitude = (data['latitude'] as num?)?.toDouble() ?? 0.0;
      longitude = (data['longitude'] as num?)?.toDouble() ?? 0.0;
    } else if (data.containsKey('location')) {

      if (data['location'] is GeoPoint) {
        final geoPoint = data['location'] as GeoPoint;
        latitude = geoPoint.latitude;
        longitude = geoPoint.longitude;
      } else if (data['location'] is Map) {
        final locationMap = data['location'] as Map<String, dynamic>;
        latitude = locationMap['latitude']?.toDouble() ?? 0.0;
        longitude = locationMap['longitude']?.toDouble() ?? 0.0;
      }
    }

    DateTime alertTimestamp = DateTime.now();
    if (data.containsKey('timestamp')) {
      if (data['timestamp'] is Timestamp) {
        alertTimestamp = (data['timestamp'] as Timestamp).toDate();
      } else if (data['timestamp'] is String) {
        try {
          alertTimestamp = DateTime.parse(data['timestamp']);
        } catch (e) {
          print('Error parsing timestamp string: $e');
        }
      }
    } else if (data.containsKey('clientTimestamp')) {
      try {
        final clientTimestamp = data['clientTimestamp'] as String?;
        if (clientTimestamp != null) {
          alertTimestamp = DateTime.parse(clientTimestamp);
        }
      } catch (e) {
        print('Error parsing clientTimestamp: $e');
      }
    }

    print('Extracted coordinates: lat=$latitude, lng=$longitude');

    return AlertData(
      id: doc.id,
      location: latlng.LatLng(latitude, longitude),
      type: alertType,
      title: data['buttonName']?.toString() ?? '${alertType == 'medical' ? 'Medical' : 'SOS'} Emergency',
      description: data['locationName']?.toString() ?? 'Emergency alert',
      timestamp: alertTimestamp,
      locationName: data['locationName']?.toString(),
      userId: data['userId']?.toString(),
      buttonName: data['buttonName']?.toString(),
      accuracy: (data['accuracy'] as num?)?.toDouble(),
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
  bool _isLoading = true;

  // SMVEC University Mathagadipet coordinates and boundaries
  static const latlng.LatLng srmCenter = latlng.LatLng(11.9147, 79.6355);
  static const double srmNorthBound = 11.9180;
  static const double srmSouthBound = 11.9110;
  static const double srmEastBound = 79.6400;
  static const double srmWestBound = 79.6320;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _loadAlerts();
  }

  void _loadAlerts() {
    print('Starting to load alerts...');

    // Listen to medical emergencies
    FirestoreService.getMedicalEmergenciesStream().listen((snapshot) {
      print('Received medical emergencies update: ${snapshot.docs.length} documents');
      _updateAlerts();
    });

    // Listen to SOS alerts
    FirestoreService.getSOSAlertsStream().listen((snapshot) {
      print('Received SOS alerts update: ${snapshot.docs.length} documents');
      _updateAlerts();
    });
  }

  Future<void> _updateAlerts() async {
    print('Updating alerts...');
    try {
      final medicalSnapshot = await FirebaseFirestore.instance
          .collection('medical_emergencies')
          .get();

      final sosSnapshot = await FirebaseFirestore.instance
          .collection('sos_alerts')
          .get();

      print('Fetched ${medicalSnapshot.docs.length} medical emergencies and ${sosSnapshot.docs.length} SOS alerts');

      List<AlertData> newAlerts = [];

      // Process medical emergencies
      for (var doc in medicalSnapshot.docs) {
        try {
          final alert = AlertData.fromFirestore(doc, 'medical');
          print('Processing medical alert: ${alert.id} at ${alert.location}');

          // Check if coordinates are valid (not 0,0)
          if (alert.location.latitude != 0.0 && alert.location.longitude != 0.0) {
            // Optional: Only add alerts that are within SRM bounds
            // Comment out this condition if you want to show all alerts regardless of location
            if (_isWithinSRMBounds(alert.location)) {
              newAlerts.add(alert);
              print('Added medical alert within bounds: ${alert.id}');
            } else {
              print('Medical alert ${alert.id} outside SRM bounds: ${alert.location}');
              // Uncomment the line below if you want to show all alerts regardless of bounds
              // newAlerts.add(alert);
            }
          } else {
            print('Medical alert ${alert.id} has invalid coordinates: ${alert.location}');
          }
        } catch (e) {
          print('Error processing medical alert ${doc.id}: $e');
        }
      }

      // Process SOS alerts
      for (var doc in sosSnapshot.docs) {
        try {
          final alert = AlertData.fromFirestore(doc, 'sos');
          print('Processing SOS alert: ${alert.id} at ${alert.location}');

          if (alert.location.latitude != 0.0 && alert.location.longitude != 0.0) {
            if (_isWithinSRMBounds(alert.location)) {
              newAlerts.add(alert);
              print('Added SOS alert within bounds: ${alert.id}');
            } else {
              print('SOS alert ${alert.id} outside SRM bounds: ${alert.location}');
              // Uncomment the line below if you want to show all alerts regardless of bounds
              // newAlerts.add(alert);
            }
          } else {
            print('SOS alert ${alert.id} has invalid coordinates: ${alert.location}');
          }
        } catch (e) {
          print('Error processing SOS alert ${doc.id}: $e');
        }
      }

      print('Total alerts to display: ${newAlerts.length}');

      if (mounted) {
        setState(() {
          _alerts = newAlerts;
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error updating alerts: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  bool _isWithinSRMBounds(latlng.LatLng location) {
    final isWithin = location.latitude >= srmSouthBound &&
        location.latitude <= srmNorthBound &&
        location.longitude >= srmWestBound &&
        location.longitude <= srmEastBound;

    print('Checking bounds for ${location}: $isWithin');
    return isWithin;
  }

  List<Marker> _buildAlertMarkers() {
    print('Building ${_alerts.length} alert markers');
    return _alerts.map((alert) {
      return Marker(
        width: 35.0,
        height: 35.0,
        point: alert.location,
        child: GestureDetector(
          onTap: () => _showAlertDetails(alert),
          child: Container(
            decoration: BoxDecoration(
              color: alert.type == 'medical' ? Colors.red.withOpacity(0.9) : Colors.orange.withOpacity(0.9),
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

  // Method to open Google Maps with the specific location
  Future<void> _openInGoogleMaps(AlertData alert) async {
    final double lat = alert.location.latitude;
    final double lng = alert.location.longitude;
    final String googleMapsUrl = 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';

    try {
      final Uri uri = Uri.parse(googleMapsUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
      } else {
        // Fallback: try alternative URL schemes
        final String alternativeUrl = 'geo:$lat,$lng?q=$lat,$lng';
        final Uri alternativeUri = Uri.parse(alternativeUrl);

        if (await canLaunchUrl(alternativeUri)) {
          await launchUrl(
            alternativeUri,
            mode: LaunchMode.externalApplication,
          );
        } else {
          // Show error message if no maps app is available
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Could not open maps application'),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      }
    } catch (e) {
      print('Error opening Google Maps: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error opening maps: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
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
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildDetailRow('Type', alert.type == 'medical' ? 'Medical Emergency' : 'SOS Alert'),
                if (alert.buttonName != null)
                  _buildDetailRow('Button', alert.buttonName!),
                if (alert.locationName != null)
                  _buildDetailRow('Location', alert.locationName!),
                if (alert.userId != null)
                  _buildDetailRow('User ID', alert.userId!),
                if (alert.accuracy != null)
                  _buildDetailRow('Accuracy', '${alert.accuracy!.toStringAsFixed(2)} m'),
                _buildDetailRow('Time', alert.timestamp.toString().split('.')[0]),
                _buildDetailRow('Coordinates',
                    '${alert.location.latitude.toStringAsFixed(6)}, ${alert.location.longitude.toStringAsFixed(6)}'),
              ],
            ),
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
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
              ),
              child: Text('View on Map'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                _openInGoogleMaps(alert);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.map, size: 16),
                  SizedBox(width: 4),
                  Text('Google Maps'),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label:',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          Text(
            value,
            style: TextStyle(fontSize: 14),
          ),
        ],
      ),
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
                markers: _alerts.isEmpty ? [] : _buildAlertMarkers(),
              ),
            ],
          ),
          // Loading overlay
          if (_isLoading)
            Container(
              color: Colors.black26,
              child: Center(
                child: CircularProgressIndicator(),
              ),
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
                'SMVEC - Satellite View',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          // Alert count overlay with more details
          Positioned(
            top: MediaQuery.of(context).padding.top + 70,
            left: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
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
                if (_alerts.isNotEmpty) ...[
                  SizedBox(height: 4),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Medical: ${_alerts.where((a) => a.type == 'medical').length} | SOS: ${_alerts.where((a) => a.type == 'sos').length}',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ],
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