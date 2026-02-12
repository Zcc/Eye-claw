/**
 * API 服务模块
 *
 * 功能:
 * - 上传图像到 OpenClaw 云端
 * - 接收 AI 分析结果
 * - 管理加载状态
 *
 * API 端点:
 * - POST /api/v1/eyeclaw/upload
 * - 请求格式: multipart/form-data
 * - 响应格式: JSON { "result": "AI分析结果" }
 */

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

/**
 * API 服务类
 *
 * 职责:
 * 1. 从配置文件读取 API 配置
 * 2. 发送图像到后端
 * 3. 解析 AI 响应
 * 4. 管理加载状态
 */
class ApiService with ChangeNotifier {
  // ========== API 配置 (从环境变量读取) ==========
  /// 图像上传端点完整 URL
  String get uploadEndpoint => AppConfig.uploadApiUrl;

  /// Chat API 端点完整 URL
  String get chatEndpoint => AppConfig.chatApiUrl;

  /// 图像上传认证信息
  String get _uploadUsername => AppConfig.uploadApiUsername;
  String get _uploadToken => AppConfig.uploadApiToken;

  /// Chat API 认证信息
  String get _chatToken => AppConfig.chatApiToken;

  // ========== 状态流 ==========
  // 加载状态: 上传/分析过程中为 true
  final _loadingController = StreamController<bool>();
  Stream<bool> get loading => _loadingController.stream;

  // AI 响应结果: 分析完成后发出
  final _resultController = StreamController<String>();
  Stream<String> get result => _resultController.stream;

  // Chat History Persistence
  final List<Map<String, dynamic>> _chatHistory = [];
  List<Map<String, dynamic>> get chatHistory => List.unmodifiable(_chatHistory);

  void addChatMessage(String role, String content) {
    _chatHistory.add({'role': role, 'content': content});
    notifyListeners();
  }

  void clearChatHistory() {
    _chatHistory.clear();
    notifyListeners();
  }

  /**
   * 上传图像到后端
   *
   * 流程:
   * 1. 发送加载状态 (true)
   * 2. 创建 Multipart 请求
   * 3. 发送图像数据
   * 4. 解析响应 JSON
   * 5. 发送结果或错误
   * 6. 发送加载状态 (false)
   *
   * @param imageData 图像原始数据 (JPEG 字节)
   * @param prompt 可选的提示词/问题
   * @param lat 纬度
   * @param lng 经度
   * @param alt 海拔
   * @return AI 分析结果文本
   */
  Future<String> uploadImage(
    List<int> imageData, {
    String? prompt,
    double? lat,
    double? lng,
    double? alt,
  }) async {
    // 发送加载状态: 开始处理
    _loadingController.add(true);

    try {
      // ========== 创建 Multipart 请求 ==========
      // Multipart 适合发送文件数据
      var request = http.MultipartRequest('POST', Uri.parse(uploadEndpoint));

      // 添加 Basic Auth 认证头
      String basicAuth =
          'Basic ${base64Encode(utf8.encode('$_uploadUsername:$_uploadToken'))}';
      request.headers['Authorization'] = basicAuth;

      // 添加图像文件
      // 'image': 后端字段名
      // filename: 上传后的文件名
      request.files.add(
        http.MultipartFile.fromBytes(
          'image', // 后端字段名
          imageData, // 图像字节
          filename: 'capture.jpg', // 文件名
        ),
      );

      // 如果有提示词，添加到字段
      if (prompt != null && prompt.isNotEmpty) {
        request.fields['prompt'] = prompt;
      }

      // 添加定位信息
      if (lat != null) request.fields['lat'] = lat.toString();
      if (lng != null) request.fields['lng'] = lng.toString();
      if (alt != null) request.fields['alt'] = alt.toString();

      // ========== 发送请求 ==========
      var response = await request.send();

      // ========== 处理响应 ==========
      if (response.statusCode == 200) {
        // 成功: 解析响应体
        var responseData = await response.stream.bytesToString();

        // JSON 解析 (支持多种字段名)
        var json = jsonDecode(responseData);

        // 优先取 'result'，备选 'text'
        String result = json['result'] ?? json['text'] ?? '';

        // 发送结果到 UI
        _resultController.add(result);

        return result;
      } else {
        // HTTP 错误
        String error = 'Upload failed: ${response.statusCode}';
        _resultController.add(error);
        throw Exception(error);
      }
    } catch (e) {
      // 网络/解析错误
      String error = 'Error: $e';
      _resultController.add(error);
      rethrow; // 让调用方知道出错
    } finally {
      // 无论成功失败，都关闭加载状态
      _loadingController.add(false);
    }
  }

  /**
   * Chat with AI (Streaming)
   *
   * @param message User message
   */
  Future<void> chatWithAI(String message) async {
    final client = http.Client();
    try {
      // 1. Add user message
      addChatMessage('user', message);

      // 2. Add placeholder for assistant response
      _chatHistory.add({'role': 'assistant', 'content': ''});
      final assistantIndex = _chatHistory.length - 1;
      notifyListeners(); // Update UI to show empty bubble

      // 3. Prepare messages for API (exclude the empty placeholder)
      List<Map<String, dynamic>> messages = _chatHistory.sublist(
        0,
        assistantIndex,
      );

      // 4. Create Request
      var request = http.Request('POST', Uri.parse(chatEndpoint));
      request.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $_chatToken',
      });
      request.body = jsonEncode({
        'model': 'openclaw-main',
        'messages': messages,
        'stream': true, // Enable Streaming
      });

      // 5. Send Request
      var response = await client.send(request);

      if (response.statusCode != 200) {
        var body = await response.stream.bytesToString();
        _chatHistory[assistantIndex]['content'] =
            "Error: ${response.statusCode} $body";
        notifyListeners();
        throw Exception('Chat failed: ${response.statusCode} $body');
      }

      // 6. Process Stream
      String fullContent = "";
      await response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach((line) {
            if (line.startsWith('data: ')) {
              var data = line.substring(6).trim();
              if (data == '[DONE]') return;

              try {
                var json = jsonDecode(data);
                var delta = json['choices']?[0]?['delta'];
                if (delta != null && delta['content'] != null) {
                  fullContent += delta['content'];
                  _chatHistory[assistantIndex]['content'] = fullContent;
                  notifyListeners(); // Trigger UI rebuild with new token
                }
              } catch (e) {
                debugPrint('Error parsing stream data: $e');
              }
            }
          });
    } catch (e) {
      debugPrint('Chat Error: $e');
      // Update the last message if it's the one we failed on
      if (_chatHistory.isNotEmpty &&
          _chatHistory.last['role'] == 'assistant' &&
          (_chatHistory.last['content'] as String).isEmpty) {
        _chatHistory.last['content'] = "Error: $e";
        notifyListeners();
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  /// 清理资源
  @override
  void dispose() {
    _loadingController.close();
    _resultController.close();
    super.dispose();
  }
}
