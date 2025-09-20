import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:image/image.dart' as img;

class Message {
  final String text;
  final bool isUser;
  final String? imageBase64;
  final DateTime timestamp;
  final bool isError;

  Message({
    required this.text,
    required this.isUser,
    this.imageBase64,
    required this.timestamp,
    this.isError = false,
  });
}

class SecurityDashboard extends StatefulWidget {
  final List<CameraDescription> cameras;

  const SecurityDashboard({Key? key, required this.cameras}) : super(key: key);

  @override
  _SecurityDashboardState createState() => _SecurityDashboardState();
}

class _SecurityDashboardState extends State<SecurityDashboard>
    with SingleTickerProviderStateMixin {
  late CameraController _cameraController;
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  List<Message> _messages = [];
  bool _isInitialized = false;
  bool _isLoading = false;

  // Get API key from environment variables
  String get _groqApiKey {
    final apiKey = dotenv.env['GROQ_API_KEY'];
    if (apiKey == null || apiKey.isEmpty) {
      throw Exception('GROQ_API_KEY not found in environment variables');
    }
    return apiKey;
  }

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeIn),
    );
    _initializeCamera();
    _addWelcomeMessage();
    _animationController.forward();
  }

  void _addWelcomeMessage() {
    setState(() {
      _messages.add(Message(
        text: "🔒 Security Lane Monitor initialized successfully!\n\n"
            "Ask me about the current situation in any lane:\n"
            "• 'What's happening in lane 1?'\n"
            "• 'Analyze the current situation'\n"
            "• 'Show me lane security status'",
        isUser: false,
        timestamp: DateTime.now(),
      ));
    });
  }

  Future<void> _initializeCamera() async {
    if (widget.cameras.isNotEmpty) {
      _cameraController = CameraController(
        widget.cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
      );

      try {
        await _cameraController.initialize();
        if (mounted) {
          setState(() {
            _isInitialized = true;
          });
        }
      } catch (e) {
        print('Error initializing camera: $e');
        if (mounted) {
          _showErrorMessage('Camera initialization failed: ${e.toString()}');
        }
      }
    } else {
      _showErrorMessage('No cameras available on this device');
    }
  }

  void _showErrorMessage(String error) {
    setState(() {
      _messages.add(Message(
        text: "❌ $error",
        isUser: false,
        timestamp: DateTime.now(),
        isError: true,
      ));
    });
    _scrollToBottom();
  }

  // Image compression function
  Future<String> _compressImage(Uint8List imageBytes) async {
    try {
      // Decode the image
      img.Image? image = img.decodeImage(imageBytes);
      if (image == null) {
        throw Exception('Failed to decode image');
      }

      // Calculate new dimensions while maintaining aspect ratio
      int maxWidth = 1024;
      int maxHeight = 768;

      double aspectRatio = image.width / image.height;
      int newWidth, newHeight;

      if (aspectRatio > maxWidth / maxHeight) {
        newWidth = maxWidth;
        newHeight = (maxWidth / aspectRatio).round();
      } else {
        newHeight = maxHeight;
        newWidth = (maxHeight * aspectRatio).round();
      }

      // Resize the image
      img.Image resizedImage = img.copyResize(
        image,
        width: newWidth,
        height: newHeight,
        interpolation: img.Interpolation.linear,
      );

      // Encode to JPEG with quality compression
      List<int> compressedBytes = img.encodeJpg(resizedImage, quality: 85);

      // Convert to base64
      String base64String = base64Encode(compressedBytes);

      // Calculate compressed size
      double compressedSizeKB = compressedBytes.length / 1024;
      double originalSizeKB = imageBytes.length / 1024;

      print(
          'Image compression: ${originalSizeKB.toStringAsFixed(1)}KB → ${compressedSizeKB.toStringAsFixed(1)}KB');
      print('New dimensions: ${newWidth}x${newHeight}');

      // Check if still too large (4MB limit for base64)
      if (base64String.length > 4 * 1024 * 1024 * 0.75) {
        // Account for base64 encoding overhead
        throw Exception(
            'Compressed image still too large: ${compressedSizeKB.toStringAsFixed(1)}KB');
      }

      return base64String;
    } catch (e) {
      print('Image compression error: $e');
      rethrow;
    }
  }

  Future<String> _captureAndAnalyzeImage() async {
    try {
      if (!_cameraController.value.isInitialized) {
        return "❌ Camera not initialized. Please check camera permissions.";
      }

      // Show capturing message
      setState(() {
        _messages.add(Message(
          text: "📸 Capturing image from camera...",
          isUser: false,
          timestamp: DateTime.now(),
        ));
      });
      _scrollToBottom();

      final XFile image = await _cameraController.takePicture();
      final Uint8List imageBytes = await File(image.path).readAsBytes();

      // Show compression message
      setState(() {
        _messages.add(Message(
          text: "🗜️ Compressing image for optimal transmission...",
          isUser: false,
          timestamp: DateTime.now(),
        ));
      });
      _scrollToBottom();

      // Compress the image
      final String compressedBase64Image = await _compressImage(imageBytes);

      // Update message with captured and compressed image
      setState(() {
        _messages.add(Message(
          text:
          "🔍 Image captured and compressed successfully. Analyzing with AI...",
          isUser: false,
          imageBase64: compressedBase64Image,
          timestamp: DateTime.now(),
        ));
      });
      _scrollToBottom();

      return await _analyzeImageWithGroq(compressedBase64Image);
    } catch (e) {
      return "❌ Error processing image: ${e.toString()}";
    }
  }

  Future<String> _analyzeImageWithGroq(String base64Image) async {
    try {
      // Calculate base64 image size for debugging
      final base64Size = base64Image.length;
      final imageSizeKB =
          (base64Size * 0.75) / 1024; // Rough estimate of decoded size
      print('Final base64 image size: ${imageSizeKB.toStringAsFixed(2)} KB');

      final requestBody = {
        'model':
        'meta-llama/llama-4-scout-17b-16e-instruct', // Updated to supported model
        'messages': [
          {
            'role': 'system',
            'content':
            'You are a professional security monitoring AI assistant. Analyze the provided security camera image and provide a detailed report focusing on: people count, activities, vehicles, potential security concerns, and overall situation assessment. Keep the response concise but informative.'
          },
          {
            'role': 'user',
            'content': [
              {
                'type': 'text',
                'text':
                'Analyze this security camera image and provide a security assessment report. What do you observe?'
              },
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/jpeg;base64,$base64Image'}
              }
            ]
          }
        ],
        'max_completion_tokens':
        800, // Increased from 500 for more detailed analysis
        'temperature': 0.2,
      };

      print('Making API request to Groq with updated model...');
      final response = await http.post(
        Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
        headers: {
          'Authorization': 'Bearer $_groqApiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(requestBody),
      );

      print('API Response Status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['choices'] != null &&
            data['choices'].isNotEmpty &&
            data['choices'][0]['message'] != null &&
            data['choices'][0]['message']['content'] != null) {
          return data['choices'][0]['message']['content'];
        } else {
          print('Invalid response structure: $data');
          return "❌ Invalid response format from AI service";
        }
      } else {
        // Log the full error response for debugging
        final errorBody = response.body;
        print('API Error ${response.statusCode}: $errorBody');

        if (response.statusCode == 400) {
          try {
            final errorData = jsonDecode(errorBody);
            final errorMessage =
                errorData['error']?['message'] ?? 'Bad request';
            return "❌ Request Error: $errorMessage\n\nCompressed image size: ${imageSizeKB.toStringAsFixed(1)}KB.";
          } catch (e) {
            return "❌ Bad request (400). Compressed image size: ${imageSizeKB.toStringAsFixed(1)}KB. Please try again.";
          }
        } else if (response.statusCode == 401) {
          return "❌ Invalid API key. Please check your GROQ_API_KEY in the .env file.";
        } else if (response.statusCode == 413) {
          return "❌ Image payload too large (${imageSizeKB.toStringAsFixed(1)}KB). The image compression wasn't sufficient.";
        } else if (response.statusCode == 429) {
          return "❌ Rate limit exceeded. Please wait a moment and try again.";
        } else if (response.statusCode >= 500) {
          return "❌ Server error (${response.statusCode}). Please try again later.";
        } else {
          return "❌ API Error (${response.statusCode}): $errorBody";
        }
      }
    } catch (e) {
      print('Exception in _analyzeImageWithGroq: $e');
      return "❌ Network error: ${e.toString()}";
    }
  }

  Future<void> _sendMessage() async {
    if (_messageController.text.trim().isEmpty) return;

    final userMessage = _messageController.text.trim();
    _messageController.clear();

    setState(() {
      _messages.add(Message(
        text: userMessage,
        isUser: true,
        timestamp: DateTime.now(),
      ));
      _isLoading = true;
    });
    _scrollToBottom();

    // Check if the message is asking about a lane situation
    final lowerMessage = userMessage.toLowerCase();
    final isSecurityQuery = lowerMessage.contains('lane') ||
        lowerMessage.contains('situation') ||
        lowerMessage.contains('current') ||
        lowerMessage.contains('analyze') ||
        lowerMessage.contains('security') ||
        lowerMessage.contains('monitor') ||
        lowerMessage.contains('camera') ||
        lowerMessage.contains('what');

    if (isSecurityQuery) {
      try {
        final analysisResult = await _captureAndAnalyzeImage();

        setState(() {
          _messages.add(Message(
            text: "🛡️ **SECURITY ANALYSIS REPORT**\n\n$analysisResult",
            isUser: false,
            timestamp: DateTime.now(),
          ));
          _isLoading = false;
        });
      } catch (e) {
        setState(() {
          _messages.add(Message(
            text: "❌ Failed to analyze camera feed: ${e.toString()}",
            isUser: false,
            timestamp: DateTime.now(),
            isError: true,
          ));
          _isLoading = false;
        });
      }
    } else {
      // Provide guidance for security-related queries
      setState(() {
        _messages.add(Message(
          text: "🎯 **Security Assistant Ready**\n\n"
              "I'm specialized in analyzing security camera feeds and lane monitoring. "
              "Try asking:\n\n"
              "• 'What's the current situation in the lane?'\n"
              "• 'Analyze the security camera feed'\n"
              "• 'Show me the lane status'\n"
              "• 'What do you see in the camera?'\n\n"
              "I'll capture, compress, and analyze the camera image to provide detailed security insights using the latest AI vision technology.",
          isUser: false,
          timestamp: DateTime.now(),
        ));
        _isLoading = false;
      });
    }

    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _cameraController.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: Column(
          children: [
            _buildCameraPreview(),
            _buildMessagesArea(),
            _buildLoadingIndicator(),
            _buildInputArea(),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1A1A1A),
      elevation: 2,
      shadowColor: const Color(0xFF20B2AA).withOpacity(0.3),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.white),
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF20B2AA), Color(0xFF40E0D0)],
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF20B2AA).withOpacity(0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(Icons.security, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Security Lane Monitor',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
                  'AI-Powered Security Analysis v2.0',
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xFF40E0D0),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        Container(
          margin: const EdgeInsets.only(right: 16),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: _isInitialized
                ? Colors.green.withOpacity(0.15)
                : Colors.red.withOpacity(0.15),
            borderRadius: BorderRadius.circular(25),
            border: Border.all(
              color: _isInitialized ? Colors.green : Colors.red,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _isInitialized
                    ? Icons.fiber_manual_record
                    : Icons.error_outline,
                color: _isInitialized ? Colors.green : Colors.red,
                size: 14,
              ),
              const SizedBox(width: 6),
              Text(
                _isInitialized ? 'Camera Ready' : 'Camera Error',
                style: TextStyle(
                  color: _isInitialized ? Colors.green : Colors.red,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCameraPreview() {
    if (!_isInitialized) {
      return Container(
        height: 140,
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.red, width: 2),
        ),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.camera_alt_outlined, size: 40, color: Colors.red),
              SizedBox(height: 8),
              Text(
                'Camera Not Available',
                style:
                TextStyle(color: Colors.red, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      height: 140,
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF20B2AA), width: 2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF20B2AA).withOpacity(0.2),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: [
            CameraPreview(_cameraController),
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'LIVE',
                  style: TextStyle(
                    color: Color(0xFF40E0D0),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 8,
              right: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'AUTO-COMPRESS',
                  style: TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessagesArea() {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: const Color(0xFF0F0F0F),
          borderRadius: BorderRadius.circular(16),
        ),
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.all(16),
          itemCount: _messages.length,
          itemBuilder: (context, index) {
            final message = _messages[index];
            return _buildMessageBubble(message);
          },
        ),
      ),
    );
  }

  Widget _buildLoadingIndicator() {
    if (!_isLoading) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF20B2AA).withOpacity(0.1),
              borderRadius: BorderRadius.circular(25),
              border:
              Border.all(color: const Color(0xFF20B2AA).withOpacity(0.3)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    valueColor:
                    AlwaysStoppedAnimation<Color>(Color(0xFF20B2AA)),
                    strokeWidth: 2,
                  ),
                ),
                SizedBox(width: 12),
                Text(
                  'Processing with Llama 4 Scout...',
                  style: TextStyle(
                    color: Color(0xFF20B2AA),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            offset: const Offset(0, -2),
            blurRadius: 12,
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF2A2A2A),
                  borderRadius: BorderRadius.circular(28),
                  border:
                  Border.all(color: const Color(0xFF20B2AA), width: 1.5),
                ),
                child: TextField(
                  controller: _messageController,
                  decoration: const InputDecoration(
                    hintText: 'Ask about lane security status...',
                    hintStyle: TextStyle(color: Color(0xFF888888)),
                    border: InputBorder.none,
                    contentPadding:
                    EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    prefixIcon: Icon(
                      Icons.chat_bubble_outline,
                      color: Color(0xFF20B2AA),
                    ),
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  onSubmitted: (_) => _sendMessage(),
                  maxLines: null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: _sendMessage,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF20B2AA), Color(0xFF40E0D0)],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF20B2AA).withOpacity(0.4),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.send_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(Message message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!message.isUser) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: message.isError
                    ? const LinearGradient(
                    colors: [Colors.red, Colors.redAccent])
                    : const LinearGradient(
                    colors: [Color(0xFF20B2AA), Color(0xFF40E0D0)]),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color:
                    (message.isError ? Colors.red : const Color(0xFF20B2AA))
                        .withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                message.isError
                    ? Icons.error_outline
                    : Icons.smart_toy_outlined,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: message.isUser
                    ? const Color(0xFF20B2AA).withOpacity(0.1)
                    : message.isError
                    ? Colors.red.withOpacity(0.1)
                    : const Color(0xFF2A2A2A),
                borderRadius: BorderRadius.circular(18),
                border: message.isUser
                    ? Border.all(color: const Color(0xFF20B2AA), width: 1.5)
                    : message.isError
                    ? Border.all(color: Colors.red, width: 1)
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.imageBase64 != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      height: 200,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFF20B2AA), width: 2),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF20B2AA).withOpacity(0.2),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Stack(
                          children: [
                            Image.memory(
                              base64Decode(message.imageBase64!),
                              fit: BoxFit.cover,
                              width: double.infinity,
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'COMPRESSED',
                                  style: TextStyle(
                                    color: Colors.greenAccent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Text(
                    message.text,
                    style: TextStyle(
                      color: message.isError ? Colors.red[300] : Colors.white,
                      fontSize: 15,
                      height: 1.4,
                      fontWeight:
                      message.isError ? FontWeight.w500 : FontWeight.normal,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _formatTime(message.timestamp),
                    style: TextStyle(
                      color: message.isError
                          ? Colors.red.withOpacity(0.7)
                          : const Color(0xFF888888),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (message.isUser) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF40E0D0), Color(0xFF20B2AA)]),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF40E0D0).withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(Icons.person_outline,
                  color: Colors.white, size: 18),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}