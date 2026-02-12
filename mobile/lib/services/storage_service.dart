import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../models/photo_model.dart';
import '../models/chat_message.dart';

class StorageService with ChangeNotifier {
  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('eye_claw.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 1,
      onCreate: _createDB,
    );
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
    CREATE TABLE photos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      path TEXT NOT NULL,
      timestamp INTEGER NOT NULL,
      initial_analysis TEXT
    )
    ''');

    await db.execute('''
    CREATE TABLE messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      photo_id INTEGER NOT NULL,
      is_user INTEGER NOT NULL,
      text TEXT NOT NULL,
      timestamp INTEGER NOT NULL,
      FOREIGN KEY (photo_id) REFERENCES photos (id) ON DELETE CASCADE
    )
    ''');
  }

  // Photo Operations
  Future<Photo> savePhoto(List<int> imageBytes, String? initialAnalysis) async {
    // 1. Save file to app documents
    final directory = await getApplicationDocumentsDirectory();
    final filename = '${DateTime.now().millisecondsSinceEpoch}.jpg';
    final path = join(directory.path, filename);
    final file = File(path);
    await file.writeAsBytes(imageBytes);

    // 2. Save metadata to DB
    final photo = Photo(
      path: path,
      timestamp: DateTime.now(),
      initialAnalysis: initialAnalysis,
    );

    final db = await database;
    final id = await db.insert('photos', photo.toMap());

    final savedPhoto = Photo(
      id: id,
      path: path,
      timestamp: photo.timestamp,
      initialAnalysis: photo.initialAnalysis,
    );

    notifyListeners();
    return savedPhoto;
  }

  Future<List<Photo>> getPhotos() async {
    final db = await database;
    final maps = await db.query('photos', orderBy: 'timestamp DESC');
    return List.generate(maps.length, (i) => Photo.fromMap(maps[i]));
  }

  Future<void> deletePhoto(int id) async {
    final db = await database;
    // Get path to delete file
    final maps = await db.query('photos', where: 'id = ?', whereArgs: [id]);
    if (maps.isNotEmpty) {
      final path = maps.first['path'] as String;
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    }

    await db.delete('photos', where: 'id = ?', whereArgs: [id]);
    // Cascade delete handles messages? No, sqflite foreign keys might need enabling
    // For safety, let's delete messages manually or enable FK
    await db.delete('messages', where: 'photo_id = ?', whereArgs: [id]);

    notifyListeners();
  }

  // Chat Operations
  Future<void> addMessage(ChatMessage message) async {
    final db = await database;
    await db.insert('messages', message.toMap());
    notifyListeners();
  }

  Future<List<ChatMessage>> getMessages(int photoId) async {
    final db = await database;
    final maps = await db.query(
      'messages',
      where: 'photo_id = ?',
      whereArgs: [photoId],
      orderBy: 'timestamp ASC',
    );
    return List.generate(maps.length, (i) => ChatMessage.fromMap(maps[i]));
  }
}
