import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:camera/camera.dart';
import '../main.dart';
import '../services/emergency_service.dart';
import 'satellite_view.dart';
import 'security_lane_monitor.dart';

class SecuritySelectionPage extends StatefulWidget {
  final List<CameraDescription> cameras;

  const SecuritySelectionPage({Key? key, required this.cameras}) : super(key: key);

  @override
  _SecuritySelectionPageState createState() => _SecuritySelectionPageState();
}

class _SecuritySelectionPageState extends State<SecuritySelectionPage>
    with TickerProviderStateMixin {
  bool _isLoading = false;
  String? _selectedSecurityType;
  Position? _currentPosition;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  late AnimationController _fadeController;
  late AnimationController _slideController;
  late AnimationController _pulseController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _pulseAnimation;

  // Hive box for storing security data
  Box? _securityBox;

  @override
  void initState() {
    super.initState();
    _initAnimations();
    _initHive();
    _getCurrentLocation();
  }

  Future<void> _initHive() async {
    try {
      // Open Hive box for security data
      _securityBox = await Hive.openBox('security_data');
    } catch (e) {
      print('Error initializing Hive: $e');
    }
  }

  void _initAnimations() {
    _fadeController = AnimationController(
      duration: Duration(milliseconds: 1200),
      vsync: this,
    );
    _slideController = AnimationController(
      duration: Duration(milliseconds: 800),
      vsync: this,
    );
    _pulseController = AnimationController(
      duration: Duration(milliseconds: 2000),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    ));

    _slideAnimation = Tween<Offset>(
      begin: Offset(0, 0.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOutBack,
    ));

    _pulseAnimation = Tween<double>(
      begin: 1.0,
      end: 1.1,
    ).animate(CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    ));

    _fadeController.forward();
    Future.delayed(Duration(milliseconds: 300), () {
      _slideController.forward();
    });
    _pulseController.repeat(reverse: true);
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _slideController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    setState(() {
      _isLoading = true;
    });

    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _showErrorDialog('Location permission denied');
          setState(() {
            _isLoading = false;
          });
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        _showErrorDialog('Location permissions are permanently denied');
        setState(() {
          _isLoading = false;
        });
        return;
      }

      _currentPosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      _showErrorDialog('Failed to get location: $e');
    }
  }

  Future<void> _registerSecurityPersonnel(String securityType) async {
    if (_currentPosition == null) {
      _showErrorDialog('Location not available. Please try again.');
      return;
    }

    setState(() {
      _isLoading = true;
      _selectedSecurityType = securityType;
    });

    try {
      // Register security personnel using EmergencyService
      bool success = await EmergencyService.registerSecurityPersonnel(
        securityType: securityType,
        position: _currentPosition!,
        // You can add device token if you have FCM setup
        // deviceToken: 'your_device_token_here',
      );

      if (success && _securityBox != null) {
        // Store security role in Hive
        await _securityBox!.put('security_role', securityType);
        await _securityBox!.put('registration_date', DateTime.now().toIso8601String());
        await _securityBox!.put('is_active', true);
        await _securityBox!.put('last_location', {
          'latitude': _currentPosition!.latitude,
          'longitude': _currentPosition!.longitude,
          'timestamp': DateTime.now().toIso8601String(),
        });

        print('Security role stored in Hive: $securityType');
      }

      setState(() {
        _isLoading = false;
      });

      if (success) {
        _showSuccessDialog(securityType);
        await Future.delayed(Duration(seconds: 2));
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => MainNavigationPage(cameras: widget.cameras),
          ),
        );
      } else {
        _showErrorDialog('Failed to register as security personnel. Please try again.');
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      _showErrorDialog('Failed to register security personnel: ${e.toString()}');
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Color(0xFFFF6B6B).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.warning_rounded,
                color: Color(0xFFFF6B6B),
                size: 24,
              ),
            ),
            SizedBox(width: 12),
            Text(
              'Alert',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2D3748),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF4A5568),
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: Color(0xFF6366F1),
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              'OK',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showSuccessDialog(String type) {
    // Convert type to proper format for display
    String roleTitle;
    switch (type) {
      case 'medical':
        roleTitle = 'Medical Response Team';
        break;
      case 'sos':
        roleTitle = 'Emergency Response Team';
        break;
      default:
        roleTitle = '${type.substring(0, 1).toUpperCase()}${type.substring(1)} Team';
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: Colors.white,
        elevation: 0,
        title: Column(
          children: [
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Color(0xFF10B981).withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF10B981),
                size: 48,
              ),
            ),
            SizedBox(height: 16),
            Text(
              'Welcome Aboard!',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2D3748),
              ),
            ),
          ],
        ),
        content: Text(
          'You are now registered as $roleTitle member.',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF4A5568),
            height: 1.5,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color(0xFFF8FAFC),
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: CustomScrollView(
            physics: BouncingScrollPhysics(),
            slivers: [
              // Header
              SliverToBoxAdapter(
                child: SlideTransition(
                  position: _slideAnimation,
                  child: _buildHeader(),
                ),
              ),

              // Main Content
              SliverFillRemaining(
                hasScrollBody: false,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: _buildMainContent(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.all(24),
      child: Column(
        children: [
          SizedBox(height: 20),

          // Logo with Eye Icon
          ScaleTransition(
            scale: _pulseAnimation,
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF6366F1),
                    Color(0xFF8B5CF6),
                    Color(0xFFA855F7),
                  ],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0xFF6366F1).withOpacity(0.3),
                    blurRadius: 20,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Icon(
                Icons.visibility_rounded,
                size: 36,
                color: Colors.white,
              ),
            ),
          ),

          SizedBox(height: 24),

          // Title
          Text(
            'DIVYA DRISHTI',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1A202C),
              letterSpacing: 1.5,
            ),
          ),

          SizedBox(height: 8),

          // Subtitle
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: Color(0xFF6366F1).withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Security Registration',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6366F1),
                letterSpacing: 0.5,
              ),
            ),
          ),

          SizedBox(height: 32),

          // Location Status
          _buildLocationCard(),
        ],
      ),
    );
  }

  Widget _buildLocationCard() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Color(0xFF64748B).withOpacity(0.06),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: (_currentPosition != null ? Color(0xFF10B981) : Color(0xFFF59E0B))
                  .withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _currentPosition != null
                  ? Icons.location_on_rounded
                  : Icons.location_searching_rounded,
              color: _currentPosition != null ? Color(0xFF10B981) : Color(0xFFF59E0B),
              size: 24,
            ),
          ),

          SizedBox(width: 16),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _currentPosition != null ? 'Location Ready' : 'Getting Location...',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A202C),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  _currentPosition != null
                      ? 'Registration available'
                      : 'Please wait a moment',
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),

          if (_isLoading && _currentPosition == null)
            Container(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF59E0B)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMainContent() {
    return Padding(
      padding: EdgeInsets.all(24),
      child: Column(
        children: [
          SizedBox(height: 16),

          // Main Title
          Text(
            'Choose Your Role',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A202C),
            ),
          ),

          SizedBox(height: 8),

          Text(
            'Select your emergency response specialization to get started',
            style: TextStyle(
              fontSize: 15,
              color: Color(0xFF64748B),
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),

          SizedBox(height: 40),

          // Security Role Cards
          Column(
            children: [
              _buildRoleCard(
                icon: Icons.medical_information_rounded,
                title: 'Medical Response',
                description: 'Emergency medical assistance',
                colors: [Color(0xFFEC4899), Color(0xFFBE185D)],
                securityType: 'medical',
              ),

              SizedBox(height: 20),

              _buildRoleCard(
                icon: Icons.crisis_alert_rounded,
                title: 'Emergency Response',
                description: 'General emergency assistance',
                colors: [Color(0xFFEF4444), Color(0xFFDC2626)],
                securityType: 'sos',
              ),
            ],
          ),

          Spacer(),

          // Current Role Display (if exists)
          if (_securityBox != null && _securityBox!.get('security_role') != null)
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Color(0xFF10B981).withOpacity(0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Color(0xFF10B981).withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.badge_rounded,
                    color: Color(0xFF10B981),
                    size: 20,
                  ),
                  SizedBox(width: 12),
                  Text(
                    'Current: ${_securityBox!.get('security_role').toString().toUpperCase()}',
                    style: TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

          SizedBox(height: 16),

          // Footer Text
          Text(
            '24/7 emergency response network',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF94A3B8),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleCard({
    required IconData icon,
    required String title,
    required String description,
    required List<Color> colors,
    required String securityType,
  }) {
    bool isDisabled = _isLoading || _currentPosition == null;
    bool isSelected = _selectedSecurityType == securityType;
    bool isLoading = _isLoading && isSelected;

    return AnimatedContainer(
      duration: Duration(milliseconds: 200),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: isDisabled ? null : () => _registerSecurityPersonnel(securityType),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isLoading
                    ? colors[0]
                    : Color(0xFFE2E8F0),
                width: isLoading ? 2 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: isDisabled
                      ? Color(0xFF64748B).withOpacity(0.04)
                      : colors[0].withOpacity(0.1),
                  blurRadius: isDisabled ? 5 : 15,
                  offset: Offset(0, isDisabled ? 2 : 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: isDisabled
                        ? LinearGradient(colors: [Color(0xFFF1F5F9), Color(0xFFE2E8F0)])
                        : LinearGradient(colors: colors),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    icon,
                    size: 28,
                    color: isDisabled ? Color(0xFF94A3B8) : Colors.white,
                  ),
                ),

                SizedBox(width: 20),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: isDisabled ? Color(0xFF94A3B8) : Color(0xFF1A202C),
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        description,
                        style: TextStyle(
                          fontSize: 14,
                          color: isDisabled ? Color(0xFFCBD5E1) : Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),

                if (isLoading)
                  Container(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(colors[0]),
                    ),
                  )
                else
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: (isDisabled ? Color(0xFFF8FAFC) : colors[0].withOpacity(0.1)),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: isDisabled ? Color(0xFFCBD5E1) : colors[0],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}