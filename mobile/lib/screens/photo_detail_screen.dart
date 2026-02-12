import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:gal/gal.dart';
import '../models/photo_model.dart';
import '../models/chat_message.dart';
import '../services/storage_service.dart';
import '../services/api_service.dart';

class PhotoDetailScreen extends StatefulWidget {
  final Photo photo;

  const PhotoDetailScreen({super.key, required this.photo});

  @override
  State<PhotoDetailScreen> createState() => _PhotoDetailScreenState();
}

class _PhotoDetailScreenState extends State<PhotoDetailScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<ChatMessage> _messages = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadMessages();
  }

  Future<void> _loadMessages() async {
    final messages = await context.read<StorageService>().getMessages(widget.photo.id!);

    if (messages.isEmpty && widget.photo.initialAnalysis != null) {
      final initialMsg = ChatMessage(
        photoId: widget.photo.id!,
        isUser: false,
        text: widget.photo.initialAnalysis!,
        timestamp: widget.photo.timestamp,
      );
      await context.read<StorageService>().addMessage(initialMsg);
      final updatedMessages = await context.read<StorageService>().getMessages(widget.photo.id!);
      setState(() {
        _messages = updatedMessages;
      });
    } else {
      setState(() {
        _messages = messages;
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

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();

    final userMsg = ChatMessage(
      photoId: widget.photo.id!,
      isUser: true,
      text: text,
      timestamp: DateTime.now(),
    );
    await context.read<StorageService>().addMessage(userMsg);

    setState(() {
      _messages.add(userMsg);
      _isLoading = true;
    });
    _scrollToBottom();

    try {
      final imageBytes = await File(widget.photo.path).readAsBytes();
      final responseText = await context.read<ApiService>().uploadImage(
        imageBytes,
        prompt: text,
      );

      final aiMsg = ChatMessage(
        photoId: widget.photo.id!,
        isUser: false,
        text: responseText,
        timestamp: DateTime.now(),
      );
      await context.read<StorageService>().addMessage(aiMsg);

      setState(() {
        _messages.add(aiMsg);
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      setState(() {
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _deletePhoto() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text('Delete Artifact', style: GoogleFonts.robotoMono(color: Colors.white)),
        content: const Text(
          'Delete this memory record? This action cannot be undone.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await context.read<StorageService>().deletePhoto(widget.photo.id!);
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  Future<void> _saveToGallery() async {
    try {
      // 检查权限
      bool hasAccess = await Gal.hasAccess();
      if (!hasAccess) {
        await Gal.requestAccess();
      }

      // 保存
      await Gal.putImage(widget.photo.path);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved to Gallery!'), backgroundColor: Colors.green),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving: $e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: Colors.black,
        child: Stack(
          children: [
            // Background Image (Blurred)
            Positioned.fill(
              child: Image.file(
                File(widget.photo.path),
                fit: BoxFit.cover,
                color: Colors.black.withOpacity(0.7),
                colorBlendMode: BlendMode.darken,
              ),
            ),
            Positioned.fill(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(color: Colors.transparent),
              ),
            ),

            Column(
              children: [
                // Top Section: Image & AppBar
                Expanded(
                  flex: 4,
                  child: Stack(
                    children: [
                      // Main Hero Image
                      Center(
                        child: Hero(
                          tag: 'photo_${widget.photo.id}',
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(20, 100, 20, 20),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.cyanAccent.withOpacity(0.2),
                                  blurRadius: 30,
                                  spreadRadius: 5,
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.file(
                              File(widget.photo.path),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),

                      // Custom AppBar
                      SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const BackButton(color: Colors.white),
                              Text(
                                DateFormat('yyyy-MM-dd HH:mm').format(widget.photo.timestamp),
                                style: GoogleFonts.robotoMono(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.download, color: Colors.white70),
                                onPressed: _saveToGallery,
                                tooltip: "Save to Gallery",
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.white70),
                                onPressed: _deletePhoto,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Section: Chat Interface
                Expanded(
                  flex: 5,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF101010).withOpacity(0.95),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.5),
                          blurRadius: 20,
                          offset: const Offset(0, -5),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // Drag Handle
                        Center(
                          child: Container(
                            margin: const EdgeInsets.only(top: 12, bottom: 8),
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Chat List
                        Expanded(
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                            itemCount: _messages.length,
                            itemBuilder: (context, index) {
                              final msg = _messages[index];
                              final isUser = msg.isUser;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: Row(
                                  mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (!isUser) ...[
                                      const CircleAvatar(
                                        radius: 16,
                                        backgroundColor: Colors.purpleAccent,
                                        child: Icon(Icons.smart_toy, size: 16, color: Colors.white),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: isUser
                                              ? const Color(0xFF2E2E3E)
                                              : const Color(0xFF1E1E2E),
                                          borderRadius: BorderRadius.only(
                                            topLeft: const Radius.circular(20),
                                            topRight: const Radius.circular(20),
                                            bottomLeft: isUser ? const Radius.circular(20) : Radius.zero,
                                            bottomRight: isUser ? Radius.zero : const Radius.circular(20),
                                          ),
                                          border: Border.all(
                                            color: isUser
                                                ? Colors.white.withOpacity(0.05)
                                                : Colors.purpleAccent.withOpacity(0.2),
                                          ),
                                        ),
                                        child: isUser
                                            ? Text(msg.text, style: const TextStyle(color: Colors.white))
                                            : Text(msg.text, style: GoogleFonts.robotoMono(color: Colors.cyanAccent.withOpacity(0.8)))
                                                .animate().fadeIn(duration: 300.ms),
                                      ),
                                    ),
                                  ],
                                ).animate().fadeIn().slideY(begin: 0.1, end: 0),
                              );
                            },
                          ),
                        ),

                        // Input Area
                        if (_isLoading)
                          const LinearProgressIndicator(
                            minHeight: 2,
                            backgroundColor: Colors.transparent,
                            color: Colors.purpleAccent,
                          ),

                        SafeArea(
                          top: false,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _messageController,
                                    style: const TextStyle(color: Colors.white),
                                    cursorColor: Colors.cyanAccent,
                                    decoration: InputDecoration(
                                      hintText: 'Query visual intelligence...',
                                      hintStyle: TextStyle(color: Colors.white.withOpacity(0.3)),
                                      filled: true,
                                      fillColor: const Color(0xFF1A1A1A),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(30),
                                        borderSide: BorderSide.none,
                                      ),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                    ),
                                    onSubmitted: (_) => _sendMessage(),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Container(
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: [Colors.purpleAccent, Colors.deepPurple],
                                    ),
                                  ),
                                  child: IconButton(
                                    icon: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                                    onPressed: _sendMessage,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
