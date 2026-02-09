import 'package:flutter/cupertino.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class AIService {
  final SupabaseClient _supabase = Supabase.instance.client;

  // 1. Fetch API Key from Supabase
  Future<String?> _getGeminiApiKey() async {
    try {
      final response = await _supabase
          .from('app_config')
          .select('key_value')
          .eq('key_name', 'gemini_api_key')
          .maybeSingle();

      return response?['key_value'] as String?;
    } catch (e) {
      debugPrint('Error fetching API key: $e');
      return null;
    }
  }

  // 2. Analyze Image and Caption
  Future<String?> analyzePost(String imageUrl, String caption) async {
    try {
      final apiKey = await _getGeminiApiKey();
      if (apiKey == null) throw Exception("API Key not found in app_config");

      // Initialize Model (User requested 2.5 flash, falling back to 1.5-flash if 2.5 isn't public yet)
      final model = GenerativeModel(
        model: 'gemini-2.5-flash', // Note: Check if 'gemini-2.5-flash' is live in your region, otherwise use 1.5
        apiKey: apiKey,
      );

      // Download Image Bytes
      final imageResponse = await http.get(Uri.parse(imageUrl));
      if (imageResponse.statusCode != 200) throw Exception("Failed to load image");

      final prompt = TextPart(
          "Analyze this image.  "
              "Write a very short, engaging, description "
              "that adds value to this post. Don't be robotic."
      );

      final imagePart = DataPart('image/jpeg', imageResponse.bodyBytes);

      final response = await model.generateContent([
        Content.multi([prompt, imagePart])
      ]);

      return response.text;
    } catch (e) {
      debugPrint('AI Generation Error: $e');
      return null;
    }
  }
}