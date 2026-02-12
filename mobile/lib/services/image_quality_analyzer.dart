/**
 * 图像质量分析器
 *
 * 功能:
 * - 分析图像的亮度、清晰度、噪点、色温
 * - 使用 isolate 进行非阻塞处理
 * - 缓存结果以提高性能
 */

import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// 色温类型
enum ColorTemperature {
  warm,    // 偏暖 (偏黄/红)
  neutral, // 中性
  cool,    // 偏冷 (偏蓝)
}

/// 图像质量指标
class QualityMetrics {
  final double brightness;      // 0.0-1.0，目标范围 0.4-0.6
  final double sharpness;        // 高值 = 清晰
  final double noiseLevel;       // 高值 = 噪点多
  final ColorTemperature colorTemp;

  const QualityMetrics({
    required this.brightness,
    required this.sharpness,
    required this.noiseLevel,
    required this.colorTemp,
  });

  @override
  String toString() {
    return 'QualityMetrics(brightness: ${brightness.toStringAsFixed(2)}, '
           'sharpness: ${sharpness.toStringAsFixed(2)}, '
           'noise: ${noiseLevel.toStringAsFixed(2)}, '
           'colorTemp: $colorTemp)';
  }
}

/// 图像质量分析器
class ImageQualityAnalyzer {
  // 缓存机制
  QualityMetrics? _cachedMetrics;
  DateTime? _cacheTime;
  static const Duration _cacheDuration = Duration(seconds: 2);

  /// 分析图像质量（公开方法）
  Future<QualityMetrics> analyzeImage(Uint8List imageData) async {
    // 检查缓存
    if (_cachedMetrics != null &&
        _cacheTime != null &&
        DateTime.now().difference(_cacheTime!) < _cacheDuration) {
      print('[ImageAnalyzer] Using cached metrics');
      return _cachedMetrics!;
    }

    // 使用 compute isolate 进行非阻塞分析
    final metrics = await compute(_analyzeImageInIsolate, imageData);

    // 更新缓存
    _cachedMetrics = metrics;
    _cacheTime = DateTime.now();

    print('[ImageAnalyzer] Analysis complete: $metrics');
    return metrics;
  }

  /// 清除缓存
  void clearCache() {
    _cachedMetrics = null;
    _cacheTime = null;
  }
}

/// Isolate 中的图像分析函数（静态函数）
QualityMetrics _analyzeImageInIsolate(Uint8List imageData) {
  try {
    // 解码图像
    img.Image? image = img.decodeJpg(imageData);

    if (image == null) {
      print('[ImageAnalyzer] Failed to decode image');
      return const QualityMetrics(
        brightness: 0.5,
        sharpness: 0.0,
        noiseLevel: 0.0,
        colorTemp: ColorTemperature.neutral,
      );
    }

    // 性能优化：降采样至 320x240
    if (image.width > 320 || image.height > 240) {
      image = img.copyResize(
        image,
        width: 320,
        height: 240,
        interpolation: img.Interpolation.average,
      );
    }

    // 执行各项分析
    final brightness = _analyzeBrightness(image);
    final sharpness = _analyzeSharpness(image);
    final noiseLevel = _analyzeNoise(image);
    final colorTemp = _analyzeColorTemperature(image);

    return QualityMetrics(
      brightness: brightness,
      sharpness: sharpness,
      noiseLevel: noiseLevel,
      colorTemp: colorTemp,
    );
  } catch (e) {
    print('[ImageAnalyzer] Error in analysis: $e');
    return const QualityMetrics(
      brightness: 0.5,
      sharpness: 0.0,
      noiseLevel: 0.0,
      colorTemp: ColorTemperature.neutral,
    );
  }
}

/// 亮度分析：计算图像平均亮度
/// 返回 0.0-1.0，目标范围 0.4-0.6
double _analyzeBrightness(img.Image image) {
  int totalBrightness = 0;
  int pixelCount = 0;

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final pixel = image.getPixel(x, y);
      final r = pixel.r.toInt();
      final g = pixel.g.toInt();
      final b = pixel.b.toInt();

      // 使用感知亮度公式 (ITU-R BT.601)
      final brightness = (0.299 * r + 0.587 * g + 0.114 * b);
      totalBrightness += brightness.toInt();
      pixelCount++;
    }
  }

  return pixelCount > 0 ? (totalBrightness / pixelCount) / 255.0 : 0.5;
}

/// 清晰度分析：使用 Laplacian 方差法
/// 高值表示图像清晰，低值表示模糊
double _analyzeSharpness(img.Image image) {
  // 转换为灰度图
  final grayscale = img.grayscale(image);

  // Laplacian 算子 (3x3)
  final laplacian = [
    [0, -1, 0],
    [-1, 4, -1],
    [0, -1, 0],
  ];

  List<double> responses = [];

  // 应用 Laplacian 算子
  for (int y = 1; y < grayscale.height - 1; y++) {
    for (int x = 1; x < grayscale.width - 1; x++) {
      double sum = 0.0;

      for (int ky = 0; ky < 3; ky++) {
        for (int kx = 0; kx < 3; kx++) {
          final pixel = grayscale.getPixel(x + kx - 1, y + ky - 1);
          sum += pixel.r * laplacian[ky][kx];
        }
      }

      responses.add(sum.abs());
    }
  }

  // 计算方差（标准差的平方）
  if (responses.isEmpty) return 0.0;

  final mean = responses.reduce((a, b) => a + b) / responses.length;
  final variance = responses.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / responses.length;

  // 归一化到 0-100 范围（经验值）
  return (variance / 100.0).clamp(0.0, 100.0);
}

/// 噪点分析：分析局部均匀区域的方差
/// 高方差表示噪点多
double _analyzeNoise(img.Image image) {
  // 采样策略：选择图像中心区域的若干 8x8 块
  final centerX = image.width ~/ 2;
  final centerY = image.height ~/ 2;
  final blockSize = 8;

  List<double> blockVariances = [];

  // 采样 9 个块（中心和周围）
  final offsets = [
    [0, 0], // 中心
    [-32, -32], [0, -32], [32, -32], // 上方
    [-32, 0], [32, 0], // 左右
    [-32, 32], [0, 32], [32, 32], // 下方
  ];

  for (final offset in offsets) {
    final startX = centerX + offset[0];
    final startY = centerY + offset[1];

    if (startX < 0 || startY < 0 ||
        startX + blockSize >= image.width ||
        startY + blockSize >= image.height) {
      continue;
    }

    // 计算该块的方差
    List<int> values = [];
    for (int y = startY; y < startY + blockSize; y++) {
      for (int x = startX; x < startX + blockSize; x++) {
        final pixel = image.getPixel(x, y);
        final gray = (0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b).toInt();
        values.add(gray);
      }
    }

    if (values.isNotEmpty) {
      final mean = values.reduce((a, b) => a + b) / values.length;
      final variance = values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / values.length;
      blockVariances.add(variance);
    }
  }

  // 返回平均方差（归一化）
  if (blockVariances.isEmpty) return 0.0;
  final avgVariance = blockVariances.reduce((a, b) => a + b) / blockVariances.length;

  // 归一化到 0-10 范围（经验值：方差 > 100 认为是高噪点）
  return (avgVariance / 10.0).clamp(0.0, 10.0);
}

/// 色温分析：计算 R/B 通道比例
ColorTemperature _analyzeColorTemperature(img.Image image) {
  int totalR = 0;
  int totalG = 0;
  int totalB = 0;
  int pixelCount = 0;

  // 采样图像（每隔 4 个像素采样一次以提高速度）
  for (int y = 0; y < image.height; y += 4) {
    for (int x = 0; x < image.width; x += 4) {
      final pixel = image.getPixel(x, y);
      totalR += pixel.r.toInt();
      totalG += pixel.g.toInt();
      totalB += pixel.b.toInt();
      pixelCount++;
    }
  }

  if (pixelCount == 0) return ColorTemperature.neutral;

  final avgR = totalR / pixelCount;
  final avgB = totalB / pixelCount;

  // 计算 R/B 比率
  final ratio = avgB > 0 ? avgR / avgB : 1.0;

  // 阈值判断（经验值）
  if (ratio > 1.15) {
    return ColorTemperature.warm; // 红色偏多 = 偏暖
  } else if (ratio < 0.85) {
    return ColorTemperature.cool; // 蓝色偏多 = 偏冷
  } else {
    return ColorTemperature.neutral;
  }
}
