import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/storage_service.dart';
import '../models/photo_model.dart';
import 'photo_detail_screen.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late Future<List<Photo>> _photosFuture;
  List<Photo> _photos = [];
  bool _isSelectionMode = false;
  final Set<int> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _refreshPhotos();
  }

  void _refreshPhotos() {
    setState(() {
      _photosFuture = context.read<StorageService>().getPhotos();
    });
    _photosFuture.then((photos) {
      if (mounted) {
        setState(() {
          _photos = photos;
        });
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedIds.length == _photos.length) {
        _selectedIds.clear();
      } else {
        _selectedIds.clear();
        for (var photo in _photos) {
          if (photo.id != null) {
            _selectedIds.add(photo.id!);
          }
        }
      }
    });
  }

  void _toggleSelection(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text('Delete Photos', style: GoogleFonts.robotoMono(color: Colors.white)),
        content: Text(
          'Are you sure you want to delete ${_selectedIds.length} photos?',
          style: const TextStyle(color: Colors.white70),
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
      final storage = context.read<StorageService>();
      final idsToDelete = List<int>.from(_selectedIds);

      for (final id in idsToDelete) {
        await storage.deletePhoto(id);
      }

      setState(() {
        _selectedIds.clear();
        _isSelectionMode = false;
      });
      _refreshPhotos();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(color: Colors.black.withOpacity(0.5)),
          ),
        ),
        title: Text(
          _isSelectionMode ? '${_selectedIds.length} SELECTED' : 'ARCHIVES',
          style: GoogleFonts.robotoMono(
            fontWeight: FontWeight.bold,
            letterSpacing: 2.0,
            fontSize: 16,
          ),
        ),
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    _isSelectionMode = false;
                    _selectedIds.clear();
                  });
                },
              )
            : const BackButton(),
        actions: [
          if (_isSelectionMode) ...[
            IconButton(
              icon: Icon(
                _selectedIds.length == _photos.length && _photos.isNotEmpty
                    ? Icons.deselect_outlined
                    : Icons.select_all,
                color: Colors.white,
              ),
              onPressed: _toggleSelectAll,
              tooltip: _selectedIds.length == _photos.length ? 'Deselect All' : 'Select All',
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
            ),
          ],
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0F0F1A), Color(0xFF000000)],
          ),
        ),
        child: FutureBuilder<List<Photo>>(
          future: _photosFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator(color: Colors.cyanAccent));
            }

            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}', style: const TextStyle(color: Colors.red)));
            }

            final photos = snapshot.data ?? [];

            if (photos.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.photo_library_outlined, size: 64, color: Colors.white.withOpacity(0.2)),
                    const SizedBox(height: 16),
                    Text(
                      "NO ARCHIVES FOUND",
                      style: GoogleFonts.robotoMono(color: Colors.white.withOpacity(0.3)),
                    ),
                  ],
                ),
              );
            }

            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 100, 16, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.8,
              ),
              itemCount: photos.length,
              itemBuilder: (context, index) {
                final photo = photos[index];
                final isSelected = _selectedIds.contains(photo.id);

                return Animate(
                  effects: [
                    FadeEffect(duration: 500.ms, delay: (50 * index).ms),
                    SlideEffect(begin: const Offset(0, 0.1), curve: Curves.easeOutQuad, delay: (50 * index).ms),
                  ],
                  child: GestureDetector(
                    onLongPress: () {
                      if (!_isSelectionMode) {
                        setState(() {
                          _isSelectionMode = true;
                          _selectedIds.add(photo.id!);
                        });
                      }
                    },
                    onTap: () async {
                      if (_isSelectionMode) {
                        _toggleSelection(photo.id!);
                      } else {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => PhotoDetailScreen(photo: photo),
                          ),
                        );
                        _refreshPhotos();
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Card Container
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E1E1E),
                            borderRadius: BorderRadius.circular(16),
                            border: isSelected
                                ? Border.all(color: Colors.cyanAccent, width: 2)
                                : Border.all(color: Colors.white.withOpacity(0.1)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.5),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 4,
                                child: Hero(
                                  tag: 'photo_${photo.id}',
                                  child: Image.file(
                                    File(photo.path),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image)),
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 1,
                                child: Container(
                                  color: const Color(0xFF252525),
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    DateFormat('MM/dd HH:mm').format(photo.timestamp),
                                    style: GoogleFonts.robotoMono(
                                      fontSize: 10,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Selection Indicator
                        if (_isSelectionMode)
                          Positioned(
                            right: 8,
                            top: 8,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected ? Colors.cyanAccent : Colors.black54,
                                border: Border.all(color: Colors.white, width: 1.5),
                              ),
                              padding: const EdgeInsets.all(4),
                              child: isSelected
                                  ? const Icon(Icons.check, size: 16, color: Colors.black)
                                  : const SizedBox(width: 16, height: 16),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
