class Photo {
  final int? id;
  final String path;
  final DateTime timestamp;
  final String? initialAnalysis;

  Photo({
    this.id,
    required this.path,
    required this.timestamp,
    this.initialAnalysis,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'path': path,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'initial_analysis': initialAnalysis,
    };
  }

  factory Photo.fromMap(Map<String, dynamic> map) {
    return Photo(
      id: map['id'],
      path: map['path'],
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp']),
      initialAnalysis: map['initial_analysis'],
    );
  }
}
