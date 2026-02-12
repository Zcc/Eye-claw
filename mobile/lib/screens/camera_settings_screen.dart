/**
 * 相机设置界面
 *
 * 功能:
 * - 预设场景选择（户外运动、室内、夜间、自定义）
 * - 参数滑块调整（曝光、增益、亮度、对比度、饱和度）
 * - 白平衡模式选择
 */

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/camera_settings_provider.dart';
import '../services/ble_service.dart';

class CameraSettingsScreen extends StatelessWidget {
  const CameraSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bleService = context.watch<BleService>();
    final isConnected = bleService.isConnected;

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A1A2E),
        title: Text(
          'CAMERA SETTINGS',
          style: GoogleFonts.robotoMono(
            fontWeight: FontWeight.bold,
            letterSpacing: 2.0,
            fontSize: 16,
            color: Colors.white.withOpacity(0.8),
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white70),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: !isConnected
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.bluetooth_disabled,
                    size: 64,
                    color: Colors.white.withOpacity(0.3),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'DEVICE NOT CONNECTED',
                    style: GoogleFonts.robotoMono(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Please connect to Eye-Claw first',
                    style: GoogleFonts.robotoMono(
                      color: Colors.white.withOpacity(0.3),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ========== 自动调整开关 ==========
                  _buildSectionTitle('AUTO-ADJUSTMENT'),
                  const SizedBox(height: 12),
                  const _AutoAdjustToggle(),

                  const SizedBox(height: 32),

                  // ========== 预设场景选择 ==========
                  _buildSectionTitle('PRESET SCENES'),
                  const SizedBox(height: 12),
                  const _PresetSelector(),

                  const SizedBox(height: 32),

                  // ========== 曝光控制 ==========
                  _buildSectionTitle('EXPOSURE CONTROL'),
                  const SizedBox(height: 12),
                  const _ExposureSlider(),
                  const SizedBox(height: 16),
                  const _GainSlider(),

                  const SizedBox(height: 32),

                  // ========== 图像调整 ==========
                  _buildSectionTitle('IMAGE ADJUSTMENT'),
                  const SizedBox(height: 12),
                  const _BrightnessSlider(),
                  const SizedBox(height: 16),
                  const _ContrastSlider(),
                  const SizedBox(height: 16),
                  const _SaturationSlider(),

                  const SizedBox(height: 32),

                  // ========== 白平衡 ==========
                  _buildSectionTitle('WHITE BALANCE'),
                  const SizedBox(height: 12),
                  const _WhiteBalanceSelector(),

                  const SizedBox(height: 32),

                  // ========== 提示信息 ==========
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blueAccent.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.blueAccent.withOpacity(0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline,
                          color: Colors.blueAccent,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Settings apply to next capture. Changes are saved on the device.',
                            style: GoogleFonts.robotoMono(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),
                ],
              ),
            ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: GoogleFonts.robotoMono(
        color: Colors.cyanAccent,
        fontSize: 12,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.5,
      ),
    );
  }
}

// ========== 自动调整开关 ==========
class _AutoAdjustToggle extends StatelessWidget {
  const _AutoAdjustToggle();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();
    final isEnabled = provider.autoAdjustEnabled;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isEnabled
            ? Colors.greenAccent.withOpacity(0.1)
            : Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isEnabled
              ? Colors.greenAccent.withOpacity(0.3)
              : Colors.white.withOpacity(0.1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Smart Auto-Adjust',
                      style: GoogleFonts.robotoMono(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Automatically optimizes camera settings based on image quality analysis',
                      style: GoogleFonts.robotoMono(
                        color: Colors.white60,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Switch(
                value: isEnabled,
                activeColor: Colors.greenAccent,
                onChanged: (value) {
                  provider.setAutoAdjustEnabled(value);
                },
              ),
            ],
          ),
          if (isEnabled) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.greenAccent.withOpacity(0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.auto_awesome,
                    color: Colors.greenAccent,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AI analyzes brightness, sharpness, noise, and color temperature to optimize each image',
                      style: GoogleFonts.robotoMono(
                        color: Colors.greenAccent,
                        fontSize: 9,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ========== 预设场景选择器 ==========
class _PresetSelector extends StatelessWidget {
  const _PresetSelector();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();
    final currentPreset = provider.currentPreset;

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _PresetButton(
          icon: Icons.auto_awesome,
          label: 'AI Auto',
          description: 'Smart auto-adjust',
          isSelected: currentPreset == CameraPreset.auto,
          onTap: () => provider.applyPreset(CameraPreset.auto),
          color: Colors.greenAccent,
        ),
        _PresetButton(
          icon: Icons.directions_run,
          label: 'Outdoor',
          description: 'Fast shutter for motion',
          isSelected: currentPreset == CameraPreset.outdoor,
          onTap: () => provider.applyPreset(CameraPreset.outdoor),
        ),
        _PresetButton(
          icon: Icons.home,
          label: 'Indoor',
          description: 'Balanced for office',
          isSelected: currentPreset == CameraPreset.indoor,
          onTap: () => provider.applyPreset(CameraPreset.indoor),
        ),
        _PresetButton(
          icon: Icons.nights_stay,
          label: 'Night',
          description: 'Low-light optimized',
          isSelected: currentPreset == CameraPreset.night,
          onTap: () => provider.applyPreset(CameraPreset.night),
        ),
        _PresetButton(
          icon: Icons.tune,
          label: 'Custom',
          description: 'Manual settings',
          isSelected: currentPreset == CameraPreset.custom,
          onTap: () => provider.applyPreset(CameraPreset.custom),
        ),
      ],
    );
  }
}

class _PresetButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final bool isSelected;
  final VoidCallback onTap;
  final Color? color;

  const _PresetButton({
    required this.icon,
    required this.label,
    required this.description,
    required this.isSelected,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = color ?? Colors.purpleAccent;
    final displayColor = isSelected ? baseColor : Colors.white38;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: (MediaQuery.of(context).size.width - 56) / 2,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected
              ? baseColor.withOpacity(0.15)
              : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: displayColor,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: displayColor, size: 24),
            const SizedBox(height: 8),
            Text(
              label,
              style: GoogleFonts.robotoMono(
                color: displayColor,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              description,
              style: GoogleFonts.robotoMono(
                color: displayColor.withOpacity(0.6),
                fontSize: 10,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ========== 曝光滑块 ==========
class _ExposureSlider extends StatelessWidget {
  const _ExposureSlider();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();

    return _ParameterSlider(
      label: 'Exposure',
      value: provider.exposure.toDouble(),
      min: 0,
      max: 1200,
      divisions: 120,
      valueLabel: '${provider.exposure}',
      hint: _getExposureHint(provider.exposure),
      onChanged: (value) => provider.setExposure(value.round()),
    );
  }

  String _getExposureHint(int value) {
    if (value < 150) return 'Very fast shutter (anti-blur)';
    if (value < 300) return 'Fast shutter (outdoor)';
    if (value < 500) return 'Normal shutter (indoor)';
    return 'Slow shutter (low light)';
  }
}

// ========== 增益滑块 ==========
class _GainSlider extends StatelessWidget {
  const _GainSlider();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();

    return _ParameterSlider(
      label: 'Gain (ISO)',
      value: provider.gain.toDouble(),
      min: 0,
      max: 30,
      divisions: 30,
      valueLabel: '${provider.gain}',
      hint: _getGainHint(provider.gain),
      onChanged: (value) => provider.setGain(value.round()),
    );
  }

  String _getGainHint(int value) {
    if (value < 5) return 'Low gain (bright scenes)';
    if (value < 10) return 'Medium gain (indoor)';
    return 'High gain (dark scenes, more noise)';
  }
}

// ========== 亮度滑块 ==========
class _BrightnessSlider extends StatelessWidget {
  const _BrightnessSlider();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();

    return _ParameterSlider(
      label: 'Brightness',
      value: provider.brightness.toDouble(),
      min: -2,
      max: 2,
      divisions: 4,
      valueLabel: '${provider.brightness}',
      hint: '',
      onChanged: (value) => provider.setBrightness(value.round()),
    );
  }
}

// ========== 对比度滑块 ==========
class _ContrastSlider extends StatelessWidget {
  const _ContrastSlider();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();

    return _ParameterSlider(
      label: 'Contrast',
      value: provider.contrast.toDouble(),
      min: -2,
      max: 2,
      divisions: 4,
      valueLabel: '${provider.contrast}',
      hint: '',
      onChanged: (value) => provider.setContrast(value.round()),
    );
  }
}

// ========== 饱和度滑块 ==========
class _SaturationSlider extends StatelessWidget {
  const _SaturationSlider();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();

    return _ParameterSlider(
      label: 'Saturation',
      value: provider.saturation.toDouble(),
      min: -2,
      max: 2,
      divisions: 4,
      valueLabel: '${provider.saturation}',
      hint: '',
      onChanged: (value) => provider.setSaturation(value.round()),
    );
  }
}

// ========== 通用参数滑块组件 ==========
class _ParameterSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String valueLabel;
  final String hint;
  final ValueChanged<double> onChanged;

  const _ParameterSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.hint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: GoogleFonts.robotoMono(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.purpleAccent.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  valueLabel,
                  style: GoogleFonts.robotoMono(
                    color: Colors.purpleAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              hint,
              style: GoogleFonts.robotoMono(
                color: Colors.white38,
                fontSize: 10,
              ),
            ),
          ],
          const SizedBox(height: 8),
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor: Colors.purpleAccent,
              inactiveTrackColor: Colors.white.withOpacity(0.1),
              thumbColor: Colors.purpleAccent,
              overlayColor: Colors.purpleAccent.withOpacity(0.2),
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

// ========== 白平衡选择器 ==========
class _WhiteBalanceSelector extends StatelessWidget {
  const _WhiteBalanceSelector();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraSettingsProvider>();
    final currentWB = provider.whiteBalance;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _WBButton(label: 'Auto', value: 0, current: currentWB, onTap: provider.setWhiteBalance),
        _WBButton(label: 'Sunny', value: 1, current: currentWB, onTap: provider.setWhiteBalance),
        _WBButton(label: 'Cloudy', value: 2, current: currentWB, onTap: provider.setWhiteBalance),
        _WBButton(label: 'Office', value: 3, current: currentWB, onTap: provider.setWhiteBalance),
        _WBButton(label: 'Home', value: 4, current: currentWB, onTap: provider.setWhiteBalance),
      ],
    );
  }
}

class _WBButton extends StatelessWidget {
  final String label;
  final int value;
  final int current;
  final Function(int) onTap;

  const _WBButton({
    required this.label,
    required this.value,
    required this.current,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isSelected = value == current;

    return InkWell(
      onTap: () => onTap(value),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.orangeAccent.withOpacity(0.2)
              : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.orangeAccent : Colors.white.withOpacity(0.2),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.robotoMono(
            color: isSelected ? Colors.orangeAccent : Colors.white60,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }
}
