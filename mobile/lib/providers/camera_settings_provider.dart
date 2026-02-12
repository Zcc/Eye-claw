/**
 * 相机设置状态管理 Provider
 *
 * 功能:
 * - 管理所有相机参数状态（曝光、增益、亮度等）
 * - 提供预设场景（户外运动、室内、夜间、自定义）
 * - 通过 BleService 发送参数更新到眼镜设备
 * - 支持自动参数调整
 */

import 'package:flutter/material.dart';
import '../services/ble_service.dart';
import '../services/camera_auto_adjuster.dart';

/// 预设场景枚举
enum CameraPreset {
  auto,       // AI 自动调整: 智能优化所有参数
  outdoor,    // 户外运动: 快速快门，低增益
  indoor,     // 室内标准: 平衡设置
  night,      // 夜间低光: 高曝光，高增益
  custom,     // 自定义: 用户手动调整
}

class CameraSettingsProvider with ChangeNotifier {
  final BleService _bleService;

  CameraSettingsProvider(this._bleService);

  // ========== 相机参数状态 ==========
  int _exposure = 200;        // 曝光值 (0-1200)
  int _gain = 3;              // 增益值 (0-30)
  int _brightness = 0;        // 亮度 (-2 到 +2)
  int _contrast = 0;          // 对比度 (-2 到 +2)
  int _saturation = 0;        // 饱和度 (-2 到 +2)
  int _whiteBalance = 0;      // 白平衡 (0=Auto, 1=Sunny, 2=Cloudy, 3=Office, 4=Home)

  CameraPreset _currentPreset = CameraPreset.auto;

  // ========== 自动调整状态 ==========
  bool _autoAdjustEnabled = true;
  DateTime? _lastAutoAdjustTime;

  // ========== Getters ==========
  bool get autoAdjustEnabled => _autoAdjustEnabled;
  int get exposure => _exposure;
  int get gain => _gain;
  int get brightness => _brightness;
  int get contrast => _contrast;
  int get saturation => _saturation;
  int get whiteBalance => _whiteBalance;
  CameraPreset get currentPreset => _currentPreset;

  /// 白平衡模式名称
  String get whiteBalanceLabel {
    switch (_whiteBalance) {
      case 0: return 'Auto';
      case 1: return 'Sunny';
      case 2: return 'Cloudy';
      case 3: return 'Office';
      case 4: return 'Home';
      default: return 'Auto';
    }
  }

  // ========== 自动调整控制 ==========
  /// 设置自动调整开关
  void setAutoAdjustEnabled(bool enabled) {
    _autoAdjustEnabled = enabled;
    notifyListeners();
    print('[CameraSettings] Auto-adjust ${enabled ? "enabled" : "disabled"}');
  }

  /// 获取当前设置（用于自动调整算法）
  CurrentCameraSettings getCurrentSettings() {
    return CurrentCameraSettings(
      exposure: _exposure,
      gain: _gain,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      whiteBalance: _whiteBalance,
    );
  }

  /// 应用自动调整建议（不切换到 Custom 预设）
  Future<void> applyAutoAdjustments(CameraAdjustments adjustments) async {
    if (!_autoAdjustEnabled) {
      print('[CameraSettings] Auto-adjust disabled, skipping');
      return;
    }

    print('[CameraSettings] Applying auto-adjustments: $adjustments');

    // 记录调整时间
    _lastAutoAdjustTime = DateTime.now();

    // 按序发送参数，每个间隔 50ms（避免 BLE 拥塞）
    if (adjustments.exposure != null) {
      _exposure = adjustments.exposure!;
      await _bleService.setCameraParameter('EXP', _exposure);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    if (adjustments.gain != null) {
      _gain = adjustments.gain!;
      await _bleService.setCameraParameter('GAIN', _gain);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    if (adjustments.brightness != null) {
      _brightness = adjustments.brightness!;
      await _bleService.setCameraParameter('BRIGHT', _brightness);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    if (adjustments.contrast != null) {
      _contrast = adjustments.contrast!;
      await _bleService.setCameraParameter('CONT', _contrast);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    if (adjustments.saturation != null) {
      _saturation = adjustments.saturation!;
      await _bleService.setCameraParameter('SAT', _saturation);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    if (adjustments.whiteBalance != null) {
      _whiteBalance = adjustments.whiteBalance!;
      await _bleService.setCameraParameter('WB', _whiteBalance);
      await Future.delayed(const Duration(milliseconds: 50));
    }

    // 通知 UI 更新（显示最新参数值）
    notifyListeners();
    print('[CameraSettings] Auto-adjustments applied successfully');
  }

  // ========== 预设场景应用 ==========
  /// 应用预设场景
  void applyPreset(CameraPreset preset) {
    _currentPreset = preset;

    switch (preset) {
      case CameraPreset.auto:
        // AI 自动调整模式
        // 启用自动调整，使用平衡的初始参数（介于 outdoor 和 indoor 之间）
        _autoAdjustEnabled = true;
        _exposure = 30;
        _gain = 0;
        _brightness = 0;
        _contrast = 0;
        _saturation = 0;
        _whiteBalance = 0; // Auto
        print('[CameraSettings] Switched to AI Auto mode - auto-adjust enabled');
        break;

      case CameraPreset.outdoor:
        // 户外模式：最亮环境，最低参数
        _autoAdjustEnabled = false;
        _exposure = 10;
        _gain = 0;
        _brightness = 0;
        _contrast = 0;
        _saturation = 0;
        _whiteBalance = 0; // Auto
        break;

      case CameraPreset.indoor:
        // 室内模式：中等光线
        _autoAdjustEnabled = false;
        _exposure = 80;
        _gain = 2;
        _brightness = 0;
        _contrast = 0;
        _saturation = 0;
        _whiteBalance = 0; // Auto
        break;

      case CameraPreset.night:
        // 夜间模式：低光环境，较高参数
        _autoAdjustEnabled = false;
        _exposure = 200;
        _gain = 6;
        _brightness = 0;
        _contrast = 0;
        _saturation = 0;
        _whiteBalance = 0; // Auto
        break;

      case CameraPreset.custom:
        // 自定义模式：保持当前值和自动调整状态不变
        break;
    }

    notifyListeners();
    _sendAllSettings();
  }

  // ========== 单个参数设置 ==========
  /// 设置曝光值并发送到设备
  Future<void> setExposure(int value) async {
    if (value < 0 || value > 1200) return;
    _exposure = value;
    // 手动调整参数时切换到自定义模式，并禁用自动调整
    _currentPreset = CameraPreset.custom;
    _autoAdjustEnabled = false;
    notifyListeners();
    await _bleService.setCameraParameter('EXP', value);
  }

  /// 设置增益值并发送到设备
  Future<void> setGain(int value) async {
    if (value < 0 || value > 30) return;
    _gain = value;
    _currentPreset = CameraPreset.custom;
    _autoAdjustEnabled = false;
    notifyListeners();
    await _bleService.setCameraParameter('GAIN', value);
  }

  /// 设置亮度并发送到设备
  Future<void> setBrightness(int value) async {
    if (value < -2 || value > 2) return;
    _brightness = value;
    _currentPreset = CameraPreset.custom;
    _autoAdjustEnabled = false;
    notifyListeners();
    await _bleService.setCameraParameter('BRIGHT', value);
  }

  /// 设置对比度并发送到设备
  Future<void> setContrast(int value) async {
    if (value < -2 || value > 2) return;
    _contrast = value;
    _currentPreset = CameraPreset.custom;
    _autoAdjustEnabled = false;
    notifyListeners();
    await _bleService.setCameraParameter('CONT', value);
  }

  /// 设置饱和度并发送到设备
  Future<void> setSaturation(int value) async {
    if (value < -2 || value > 2) return;
    _saturation = value;
    _currentPreset = CameraPreset.custom;
    _autoAdjustEnabled = false;
    notifyListeners();
    await _bleService.setCameraParameter('SAT', value);
  }

  /// 设置白平衡模式并发送到设备
  Future<void> setWhiteBalance(int mode) async {
    if (mode < 0 || mode > 4) return;
    _whiteBalance = mode;
    _currentPreset = CameraPreset.custom;
    _autoAdjustEnabled = false;
    notifyListeners();
    await _bleService.setCameraParameter('WB', mode);
  }

  // ========== 批量发送所有设置 ==========
  /// 发送所有当前设置到设备（用于预设场景切换）
  Future<void> _sendAllSettings() async {
    await _bleService.setCameraParameter('EXP', _exposure);
    await Future.delayed(const Duration(milliseconds: 50));
    await _bleService.setCameraParameter('GAIN', _gain);
    await Future.delayed(const Duration(milliseconds: 50));
    await _bleService.setCameraParameter('BRIGHT', _brightness);
    await Future.delayed(const Duration(milliseconds: 50));
    await _bleService.setCameraParameter('CONT', _contrast);
    await Future.delayed(const Duration(milliseconds: 50));
    await _bleService.setCameraParameter('SAT', _saturation);
    await Future.delayed(const Duration(milliseconds: 50));
    await _bleService.setCameraParameter('WB', _whiteBalance);

    print('[CameraSettings] All settings sent: preset=$_currentPreset');
  }
}
