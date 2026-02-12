/**
 * 相机自动调整算法
 *
 * 功能:
 * - 根据图像质量指标计算参数调整方案
 * - 防抖动逻辑（滞后阈值、去抖动、历史检测）
 * - 渐进调整策略
 */

import 'package:flutter/foundation.dart';
import 'image_quality_analyzer.dart';

/// 相机参数调整建议
class CameraAdjustments {
  final int? exposure;      // 曝光值 (0-1200)
  final int? gain;          // 增益值 (0-30)
  final int? brightness;    // 亮度 (-2 到 +2)
  final int? contrast;      // 对比度 (-2 到 +2)
  final int? saturation;    // 饱和度 (-2 到 +2)
  final int? whiteBalance;  // 白平衡模式 (0-4)

  const CameraAdjustments({
    this.exposure,
    this.gain,
    this.brightness,
    this.contrast,
    this.saturation,
    this.whiteBalance,
  });

  bool get hasAdjustments =>
      exposure != null ||
      gain != null ||
      brightness != null ||
      contrast != null ||
      saturation != null ||
      whiteBalance != null;

  @override
  String toString() {
    List<String> parts = [];
    if (exposure != null) parts.add('EXP=$exposure');
    if (gain != null) parts.add('GAIN=$gain');
    if (brightness != null) parts.add('BRIGHT=$brightness');
    if (contrast != null) parts.add('CONT=$contrast');
    if (saturation != null) parts.add('SAT=$saturation');
    if (whiteBalance != null) parts.add('WB=$whiteBalance');
    return 'CameraAdjustments(${parts.join(', ')})';
  }
}

/// 当前相机参数状态（用于传递给调整器）
class CurrentCameraSettings {
  final int exposure;
  final int gain;
  final int brightness;
  final int contrast;
  final int saturation;
  final int whiteBalance;

  const CurrentCameraSettings({
    required this.exposure,
    required this.gain,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.whiteBalance,
  });
}

/// 相机自动调整器
class CameraAutoAdjuster {
  // 防抖动机制
  DateTime? _lastAdjustmentTime;
  static const Duration _minAdjustmentInterval = Duration(milliseconds: 1500); // 缩短至 1.5 秒

  // 历史调整记录（用于检测震荡）
  final List<DateTime> _adjustmentHistory = [];
  DateTime? _cooldownUntil;
  static const Duration _cooldownDuration = Duration(seconds: 8); // 缩短冷却期
  static const int _maxAdjustmentsInWindow = 4; // 允许更多调整
  static const Duration _historyWindow = Duration(seconds: 15);

  /// 计算参数调整建议
  ///
  /// 返回 null 表示不需要调整或处于冷却期
  Future<CameraAdjustments?> calculateAdjustments(
    CurrentCameraSettings current,
    QualityMetrics metrics,
  ) async {
    // 检查冷却期
    if (_cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!)) {
      print('[AutoAdjuster] In cooldown period, skipping adjustment');
      return null;
    }

    // 检查最小调整间隔
    if (_lastAdjustmentTime != null &&
        DateTime.now().difference(_lastAdjustmentTime!) < _minAdjustmentInterval) {
      return null;
    }

    // 检测震荡（历史调整太频繁）
    _cleanupHistory();
    if (_adjustmentHistory.length >= _maxAdjustmentsInWindow) {
      print('[AutoAdjuster] Too many adjustments, entering cooldown');
      _cooldownUntil = DateTime.now().add(_cooldownDuration);
      _adjustmentHistory.clear();
      return null;
    }

    // 计算调整建议
    final adjustments = _computeAdjustments(current, metrics);

    if (adjustments.hasAdjustments) {
      // 记录调整
      _lastAdjustmentTime = DateTime.now();
      _adjustmentHistory.add(DateTime.now());
      print('[AutoAdjuster] Proposed adjustments: $adjustments');
    }

    return adjustments.hasAdjustments ? adjustments : null;
  }

  /// 清理过期的历史记录
  void _cleanupHistory() {
    final cutoff = DateTime.now().subtract(_historyWindow);
    _adjustmentHistory.removeWhere((time) => time.isBefore(cutoff));
  }

  /// 核心调整逻辑
  CameraAdjustments _computeAdjustments(
    CurrentCameraSettings current,
    QualityMetrics metrics,
  ) {
    int? newExposure;
    int? newGain;
    int? newBrightness;
    int? newContrast;
    int? newWhiteBalance;

    // 判断是否为极端情况（需要快速响应）
    bool isExtremelyBright = metrics.brightness > 0.80;  // 严重过曝
    bool isExtremelyDark = metrics.brightness < 0.20;    // 严重欠曝
    bool isVeryBright = metrics.brightness > 0.70;       // 过曝
    bool isVeryDark = metrics.brightness < 0.30;         // 欠曝

    // ========== 1. 亮度控制（优先级最高）==========

    if (isExtremelyBright) {
      // 严重过曝：激进调整
      print('[AutoAdjuster] EXTREME overexposure (${metrics.brightness.toStringAsFixed(2)}) - aggressive correction');

      // 优先大幅降低曝光
      if (current.exposure > 150) {
        newExposure = (current.exposure - 100).clamp(100, 1200); // 大步长 -100
      } else if (current.gain > 0) {
        newGain = (current.gain - 4).clamp(0, 30); // 大步长 -4
      }

    } else if (isExtremelyDark) {
      // 严重欠曝：激进调整
      print('[AutoAdjuster] EXTREME underexposure (${metrics.brightness.toStringAsFixed(2)}) - aggressive correction');

      // 优先大幅增加曝光
      if (current.exposure < 400) {
        newExposure = (current.exposure + 100).clamp(0, 600); // 大步长 +100
      } else if (current.gain < 15) {
        newGain = (current.gain + 4).clamp(0, 15); // 大步长 +4
      }

    } else if (isVeryBright) {
      // 过曝：中等调整
      print('[AutoAdjuster] Overexposure (${metrics.brightness.toStringAsFixed(2)})');

      // 优先降低曝光
      if (current.exposure > 120) {
        newExposure = (current.exposure - 60).clamp(100, 1200); // 中步长 -60
      } else if (current.gain > 0) {
        newGain = (current.gain - 3).clamp(0, 30);
      }

    } else if (isVeryDark) {
      // 欠曝：中等调整
      print('[AutoAdjuster] Underexposure (${metrics.brightness.toStringAsFixed(2)})');

      // 优先增加曝光
      if (current.exposure < 450) {
        newExposure = (current.exposure + 60).clamp(0, 600); // 中步长 +60
      } else if (current.gain < 15) {
        newGain = (current.gain + 3).clamp(0, 15);
      }

    } else if (metrics.brightness < 0.40) {
      // 轻微欠曝：小幅调整
      print('[AutoAdjuster] Slightly dark (${metrics.brightness.toStringAsFixed(2)})');

      if (current.exposure < 500) {
        newExposure = (current.exposure + 40).clamp(0, 500); // 小步长 +40
      } else if (current.gain < 12) {
        newGain = (current.gain + 2).clamp(0, 12);
      }

    } else if (metrics.brightness > 0.60) {
      // 轻微过曝：小幅调整
      print('[AutoAdjuster] Slightly bright (${metrics.brightness.toStringAsFixed(2)})');

      if (current.exposure > 150) {
        newExposure = (current.exposure - 40).clamp(100, 1200); // 小步长 -40
      } else if (current.gain > 1) {
        newGain = (current.gain - 2).clamp(0, 30);
      }
    }
    // 0.40-0.60 之间为理想区间，不调整

    // ========== 2. 噪点抑制 ==========
    // 如果噪点过高且增益较高，降低增益并补偿曝光
    if (metrics.noiseLevel > 5.0 && current.gain > 6 && newGain == null) {
      print('[AutoAdjuster] High noise detected (${metrics.noiseLevel.toStringAsFixed(2)})');

      // 降低增益
      newGain = (current.gain - 2).clamp(0, 30);

      // 补偿性增加曝光（如果不会过曝）
      if (newExposure == null && current.exposure < 400 && metrics.brightness < 0.55) {
        newExposure = (current.exposure + 30).clamp(0, 500);
      }
    }

    // ========== 3. 清晰度优化 ==========
    // 如果图像模糊（低清晰度），适当增加对比度
    if (metrics.sharpness < 15.0 && current.contrast < 2) {
      print('[AutoAdjuster] Low sharpness detected (${metrics.sharpness.toStringAsFixed(2)})');
      newContrast = (current.contrast + 1).clamp(-2, 2);
    } else if (metrics.sharpness > 50.0 && current.contrast > 0) {
      // 过度锐化，降低对比度
      newContrast = (current.contrast - 1).clamp(-2, 2);
    }

    // ========== 4. 色彩平衡 ==========
    switch (metrics.colorTemp) {
      case ColorTemperature.warm:
        // 偏暖 -> Sunny 模式
        if (current.whiteBalance != 1) {
          print('[AutoAdjuster] Warm color temp, switching to Sunny');
          newWhiteBalance = 1;
        }
        break;

      case ColorTemperature.cool:
        // 偏冷 -> Cloudy 模式
        if (current.whiteBalance != 2) {
          print('[AutoAdjuster] Cool color temp, switching to Cloudy');
          newWhiteBalance = 2;
        }
        break;

      case ColorTemperature.neutral:
        // 中性色温，保持 Auto 或当前模式
        // 不做调整
        break;
    }

    return CameraAdjustments(
      exposure: newExposure,
      gain: newGain,
      brightness: newBrightness,
      contrast: newContrast,
      whiteBalance: newWhiteBalance,
    );
  }

  /// 重置调整器状态（例如切换场景预设时）
  void reset() {
    _lastAdjustmentTime = null;
    _adjustmentHistory.clear();
    _cooldownUntil = null;
    print('[AutoAdjuster] State reset');
  }
}
