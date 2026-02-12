/**
 * Configuration Management
 * 
 * Loads environment variables from .env file
 * Provides typed access to configuration values
 * 
 * Setup:
 * 1. Copy .env.example to .env
 * 2. Fill in your actual API credentials
 * 3. Never commit .env to version control
 */

import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  /// Initialize configuration - call before runApp()
  static Future<void> initialize() async {
    await dotenv.load(fileName: ".env");
  }

  // ========== Image Upload API Configuration ==========
  /// Full URL for image upload endpoint
  static String get uploadApiUrl {
    return dotenv.env['UPLOAD_API_URL'] ??
        'http://localhost:18888/api/v1/eyeclaw/upload';
  }

  /// Username for upload endpoint Basic Auth
  static String get uploadApiUsername {
    return dotenv.env['UPLOAD_API_USERNAME'] ?? '';
  }

  /// Token for upload endpoint Basic Auth
  static String get uploadApiToken {
    return dotenv.env['UPLOAD_API_TOKEN'] ?? '';
  }

  // ========== Chat API Configuration ==========
  /// Full URL for chat endpoint
  static String get chatApiUrl {
    return dotenv.env['CHAT_API_URL'] ??
        'http://localhost:18888/v1/chat/completions';
  }

  /// Bearer Token for chat endpoint
  static String get chatApiToken {
    return dotenv.env['CHAT_API_TOKEN'] ?? '';
  }

  /// Check if upload configuration is valid
  static bool get isUploadConfigValid {
    return uploadApiUrl.isNotEmpty &&
        uploadApiUsername.isNotEmpty &&
        uploadApiToken.isNotEmpty;
  }

  /// Check if chat configuration is valid
  static bool get isChatConfigValid {
    return chatApiUrl.isNotEmpty && chatApiToken.isNotEmpty;
  }
}
