import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class ApiService {
  static const String _groqBaseUrl =
      'https://api.groq.com/openai/v1/chat/completions';
  static const String _model = 'llava-v1.5-7b-4096-preview';

  static String get _apiKey {
    final apiKey = dotenv.env['GROQ_API_KEY'];
    if (apiKey == null || apiKey.isEmpty) {
      throw ApiException(
          'GROQ_API_KEY not found in environment variables. Please check your .env file.');
    }
    return apiKey;
  }

  static Future<String> analyzeImage(String base64Image) async {
    try {
      final response = await http.post(
        Uri.parse(_groqBaseUrl),
        headers: {
          'Authorization': 'Bearer $_apiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'model': _model,
          'messages': [
            {
              'role': 'system',
              'content': _getSystemPrompt(),
            },
            {
              'role': 'user',
              'content': [
                {
                  'type': 'text',
                  'text':
                  'Analyze this security camera image and provide a comprehensive security assessment report following the structured format. Focus on statistical data and behavioral indicators.'
                },
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:image/jpeg;base64,$base64Image'}
                }
              ]
            }
          ],
          'max_tokens': 1000,
          'temperature': 0.1,
        }),
      );

      return _handleResponse(response);
    } catch (e) {
      throw ApiException('Network error: ${e.toString()}');
    }
  }

  static String _getSystemPrompt() {
    return '''You are a professional security analyst specializing in crowd monitoring and threat assessment through surveillance imagery analysis.

Analyze the provided security camera image and deliver a concise statistical security report in the following structured format:

**1. HEADCOUNT ANALYSIS**
• Total number of people visible: [Exact count]
• Demographics breakdown (if discernible): Adults/Children/Elderly
• Group formations: Singles/Pairs/Groups

**2. CONGESTION ANALYSIS**
• Crowd density level: [Low/Moderate/High/Critical]
• Average spacing between individuals: [Estimate in meters/feet]
• Traffic flow patterns: [Smooth/Restricted/Blocked]
• Bottleneck identification: [Yes/No - specify locations]

**3. UNUSUAL ACTIVITY DETECTION**
• Anomalous behaviors: [Specify or state "None detected"]
• Potential security threats: [None/Low/Medium/High risk]
• Weapon indicators: [None visible/Possible/Confirmed]
• Emergency situations: [None/Medical/Physical altercation/Evacuation needed]
• Suspicious individuals: [None identified/Person of interest detected]

**4. CROWD INTENSITY RATING**
• Overall threat level: [GREEN/YELLOW/ORANGE/RED]
• Congestion rating: [1-10 scale with justification]
• Immediate action required: [None/Monitor closely/Intervention needed/Emergency response]
• Risk factors present: [List specific concerns or state "Minimal risk"]

**SUMMARY RECOMMENDATION:**
[One-line assessment with primary action item]

''';
  }

  static String _handleResponse(http.Response response) {
    if (response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);

        if (data['choices'] != null &&
            data['choices'].isNotEmpty &&
            data['choices'][0]['message'] != null &&
            data['choices'][0]['message']['content'] != null) {
          return data['choices'][0]['message']['content'];
        } else {
          throw ApiException('Invalid response format from AI service');
        }
      } catch (e) {
        throw ApiException('Failed to parse response: ${e.toString()}');
      }
    } else if (response.statusCode == 401) {
      throw ApiException(
          'Invalid API key. Please check your GROQ_API_KEY in the .env file.');
    } else if (response.statusCode == 429) {
      throw ApiException(
          'Rate limit exceeded. Please wait a moment and try again.');
    } else if (response.statusCode >= 500) {
      throw ApiException('Server error. Please try again later.');
    } else {
      final errorBody = response.body;
      throw ApiException(
          'API request failed (${response.statusCode}): $errorBody');
    }
  }
}

class ApiException implements Exception {
  final String message;

  ApiException(this.message);

  @override
  String toString() => message;
}
