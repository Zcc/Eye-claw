/**
 * 首页 - Eye-Claw 主界面
 * Refactored for "Cool" UI/UX
 */

import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/ble_service.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';
import '../services/image_quality_analyzer.dart';
import '../services/camera_auto_adjuster.dart';
import '../providers/camera_settings_provider.dart';
import 'gallery_screen.dart';
import 'chat_screen.dart';
import 'camera_settings_screen.dart';
import 'debug_console_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Image? _capturedImage;
  String _resultText = '';
  bool _isLoading = false;
  int _captureIntervalSeconds = 15; // 默认间隔

  StreamSubscription? _connectionSubscription;
  StreamSubscription? _imageSubscription;
  StreamSubscription? _resultSubscription;
  StreamSubscription? _loadingSubscription;

  final ImagePicker _picker = ImagePicker();

  // 自动调整相关
  final ImageQualityAnalyzer _imageAnalyzer = ImageQualityAnalyzer();
  final CameraAutoAdjuster _cameraAdjuster = CameraAutoAdjuster();
  bool _isAnalyzing = false; // 防止分析队列堆积

  @override
  void initState() {
    super.initState();

    final bleService = context.read<BleService>();
    final apiService = context.read<ApiService>();

    // BLE Listener
    _connectionSubscription = bleService.connectionState.listen((connected) {
      if (connected) {
        _listenForImages();
      }
    });

    // API Result Listener
    _resultSubscription = apiService.result.listen((result) {
      if (mounted) {
        setState(() {
          _resultText = result;
          _isLoading = false;
        });
      }
    });

    // Loading Listener
    _loadingSubscription = apiService.loading.listen((loading) {
      if (mounted) {
        setState(() {
          _isLoading = loading;
        });
      }
    });
  }

  @override
  void dispose() {
    _connectionSubscription?.cancel();
    _imageSubscription?.cancel();
    _resultSubscription?.cancel();
    _loadingSubscription?.cancel();
    super.dispose();
  }

  void _listenForImages() {
    // Cancel any existing subscription to avoid duplicates on reconnect
    _imageSubscription?.cancel();

    _imageSubscription = context.read<BleService>().imageData.listen((imageData) async {
      if (imageData.isNotEmpty) {
        if (mounted) {
          setState(() {
            _capturedImage = Image.memory(
              Uint8List.fromList(imageData),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                print('[UI] Image widget error: $error');
                return Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image, color: Colors.redAccent, size: 32),
                      const SizedBox(height: 8),
                      Text(
                        "INVALID DATA STREAM\n${error.toString().split('\n').first}",
                        textAlign: TextAlign.center,
                        style: GoogleFonts.robotoMono(color: Colors.redAccent, fontSize: 10),
                      ),
                    ],
                  ),
                );
              },
            );
            _resultText = "> Image received & auto-archived.";
          });
        }

        if (!mounted) return;

        // 自动保存到 Storage
        print('[UI] Auto-saving image...');
        // Capture service before async gap
        final storageService = context.read<StorageService>();
        await storageService.savePhoto(imageData, "Auto-captured image");

        // [新增] 后台运行自动调整（非阻塞）
        _runAutoAdjustment(Uint8List.fromList(imageData));

        // Auto-upload to Backend
        if (mounted) {
          await _uploadImage(imageData);
        }
      }
    });
  }

  /// 后台执行自动参数调整（非阻塞）
  Future<void> _runAutoAdjustment(Uint8List imageData) async {
    // 跳过正在进行的分析（节流控制）
    if (_isAnalyzing) {
      print('[AutoAdjust] Analysis already in progress, skipping');
      return;
    }

    if (!mounted) return;

    // 检查自动调整是否启用
    final settingsProvider = context.read<CameraSettingsProvider>();
    if (!settingsProvider.autoAdjustEnabled) {
      return;
    }

    _isAnalyzing = true;

    try {
      print('[AutoAdjust] Starting image analysis...');

      // 分析图像质量（在 isolate 中运行，非阻塞）
      final metrics = await _imageAnalyzer.analyzeImage(imageData);

      if (!mounted) {
        _isAnalyzing = false;
        return;
      }

      // 获取当前参数
      final currentSettings = settingsProvider.getCurrentSettings();

      // 计算调整建议
      final adjustments = await _cameraAdjuster.calculateAdjustments(
        currentSettings,
        metrics,
      );

      if (!mounted) {
        _isAnalyzing = false;
        return;
      }

      // 应用调整
      if (adjustments != null && adjustments.hasAdjustments) {
        print('[AutoAdjust] Applying adjustments: $adjustments');
        await settingsProvider.applyAutoAdjustments(adjustments);
      } else {
        print('[AutoAdjust] No adjustments needed');
      }
    } catch (e) {
      print('[AutoAdjust] Error during auto-adjustment: $e');
      // 静默失败，不影响主流程
    } finally {
      _isAnalyzing = false;
    }
  }

  Future<void> _uploadImage(List<int> imageData) async {
    // Check connectivity first
    final connectivityResult = await Connectivity().checkConnectivity();
    if (connectivityResult.contains(ConnectivityResult.none)) {
        if (mounted) {
            setState(() {
                _resultText = '> Error: No uplink detected.';
                _isLoading = false;
            });
        }
        return;
    }

    if (!mounted) return;

    // Capture services before async operations
    final apiService = context.read<ApiService>();
    final storageService = context.read<StorageService>();

    setState(() {
      _isLoading = true;
      _resultText = '> Uplink established. Analyzing data stream...';
    });

    try {
      // 获取当前位置 (如果可用)
      double? lat, lng, alt;
      try {
        bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (serviceEnabled) {
          LocationPermission permission = await Geolocator.checkPermission();
          if (permission == LocationPermission.denied) {
            permission = await Geolocator.requestPermission();
          }

          if (permission == LocationPermission.whileInUse || permission == LocationPermission.always) {
            // 获取位置，超时5秒
            Position position = await Geolocator.getCurrentPosition(
              desiredAccuracy: LocationAccuracy.medium,
              timeLimit: const Duration(seconds: 5),
            );
            lat = position.latitude;
            lng = position.longitude;
            alt = position.altitude;
            print('[UI] Location acquired: $lat, $lng, alt=$alt');
          }
        }
      } catch (e) {
        print('[UI] Failed to get location: $e');
        // 继续上传，不带位置信息
      }

      final result = await apiService.uploadImage(
        imageData,
        lat: lat,
        lng: lng,
        alt: alt,
      );
      // Save the result text with the image
      // FIX: 不要再次保存图片，否则相册里会有两份 (Duplicate)
      // await storageService.savePhoto(imageData, result);

      if (mounted) {
         setState(() {
           _resultText = result;
           _isLoading = false;
         });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _resultText = '> Error: Connection terminated. $e';
          _isLoading = false;
        });
      }
    }
  }

  void _showDeviceSettingsSheet(bool isConnected) {
    if (!isConnected) {
      // 未连接时显示提示
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.bluetooth_disabled, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Please connect to device first',
                  style: GoogleFonts.robotoMono(color: Colors.white),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF333333),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.75,
                ),
                padding: const EdgeInsets.all(20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                    "DEVICE SETTINGS",
                    style: GoogleFonts.robotoMono(
                      color: Colors.cyanAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Camera Settings
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.purpleAccent.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.camera_alt, color: Colors.purpleAccent),
                    ),
                    title: Text(
                      'Camera Settings',
                      style: GoogleFonts.robotoMono(color: Colors.white),
                    ),
                    subtitle: Text(
                      'Adjust exposure, gain, white balance',
                      style: GoogleFonts.robotoMono(color: Colors.white38, fontSize: 10),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const CameraSettingsScreen()),
                      );
                    },
                  ),

                  const Divider(color: Colors.white10),

                  // Capture Interval Settings
                  Text(
                    "Auto-Capture Interval: ${_captureIntervalSeconds}s",
                    style: GoogleFonts.robotoMono(color: Colors.white70, fontSize: 12),
                  ),
                  Slider(
                    value: _captureIntervalSeconds.toDouble(),
                    min: 5,
                    max: 60,
                    divisions: 11,
                    activeColor: Colors.purpleAccent,
                    onChanged: (value) {
                      setSheetState(() {
                        _captureIntervalSeconds = value.round();
                      });
                      setState(() {
                        _captureIntervalSeconds = value.round();
                      });
                    },
                    onChangeEnd: (value) {
                      context.read<BleService>().setCaptureInterval(value.round() * 1000);
                    },
                  ),

                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purpleAccent.withValues(alpha: 0.3),
                      foregroundColor: Colors.purpleAccent,
                    ),
                    onPressed: () {
                      context.read<BleService>().sendCaptureCommand();
                      Navigator.pop(sheetContext);
                    },
                    icon: const Icon(Icons.camera, size: 18),
                    label: const Text("TRIGGER TEST SHOT"),
                  ),

                  const SizedBox(height: 16),
                  const Divider(color: Colors.white10),

                  // Debug Console
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.greenAccent.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.bug_report, color: Colors.greenAccent),
                    ),
                    title: Text(
                      'Debug Console',
                      style: GoogleFonts.robotoMono(color: Colors.white),
                    ),
                    subtitle: Text(
                      'View device logs and diagnostics',
                      style: GoogleFonts.robotoMono(color: Colors.white38, fontSize: 10),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: Colors.white38),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (context) => const DebugConsoleScreen()),
                      );
                    },
                  ),

                  const SizedBox(height: 16),
                  const Divider(color: Colors.white10),
                  const SizedBox(height: 8),

                  // Restart & Shutdown
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.orangeAccent,
                            side: const BorderSide(color: Colors.orangeAccent),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () {
                            showDialog(
                              context: sheetContext,
                              builder: (ctx) => AlertDialog(
                                backgroundColor: const Color(0xFF222222),
                                title: const Text("Restart Device", style: TextStyle(color: Colors.white)),
                                content: const Text(
                                  "Restart the eyewear device? This is equivalent to pressing the RESET button.",
                                  style: TextStyle(color: Colors.white70),
                                ),
                                actions: [
                                  TextButton(
                                    child: const Text("CANCEL"),
                                    onPressed: () => Navigator.pop(ctx),
                                  ),
                                  TextButton(
                                    child: const Text("RESTART", style: TextStyle(color: Colors.orangeAccent)),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      Navigator.pop(sheetContext);
                                      context.read<BleService>().restartRemoteDevice();
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text("RESTART"),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: const BorderSide(color: Colors.redAccent),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () {
                            showDialog(
                              context: sheetContext,
                              builder: (ctx) => AlertDialog(
                                backgroundColor: const Color(0xFF222222),
                                title: const Text("Remote Shutdown", style: TextStyle(color: Colors.white)),
                                content: const Text(
                                  "Turn off the eyewear device remotely? You will need to press the physical button to turn it back on.",
                                  style: TextStyle(color: Colors.white70),
                                ),
                                actions: [
                                  TextButton(
                                    child: const Text("CANCEL"),
                                    onPressed: () => Navigator.pop(ctx),
                                  ),
                                  TextButton(
                                    child: const Text("SHUT DOWN", style: TextStyle(color: Colors.redAccent)),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      Navigator.pop(sheetContext);
                                      context.read<BleService>().shutdownRemoteDevice();
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                          icon: const Icon(Icons.power_settings_new, size: 18),
                          label: const Text("SHUTDOWN"),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showImageSourceActionSheet() {
    final bool isConnected = context.read<BleService>().isConnected;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: Wrap(
            children: <Widget>[
              if (isConnected)
                ListTile(
                  leading: const Icon(Icons.linked_camera, color: Colors.greenAccent),
                  title: Text('Remote Neural Link (ESP32)', style: GoogleFonts.robotoMono(color: Colors.white)),
                  subtitle: Text('Trigger external visual sensor', style: GoogleFonts.robotoMono(color: Colors.white38, fontSize: 10)),
                  onTap: () {
                    Navigator.pop(context);
                    context.read<BleService>().sendCaptureCommand();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: Colors.cyanAccent),
                title: Text('Initialize Local Camera', style: GoogleFonts.robotoMono(color: Colors.white)),
                onTap: () {
                  Navigator.pop(context);
                  _pickAndUploadImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library, color: Colors.purpleAccent),
                title: Text('Access Archives', style: GoogleFonts.robotoMono(color: Colors.white)),
                onTap: () {
                  Navigator.pop(context);
                  _pickAndUploadImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        imageQuality: 80,
      );

      if (photo != null) {
        final Uint8List imageData = await photo.readAsBytes();
        setState(() {
          _capturedImage = Image.memory(imageData, fit: BoxFit.cover);
        });
        _uploadImage(imageData.toList());
      }
    } catch (e) {
      print('[UI] Error picking image: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    var bleService = context.watch<BleService>();
    bool isConnected = bleService.isConnected;
    bool isScanning = bleService.isScanning;
    bool isConnecting = bleService.isConnecting;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          'EYE-CLAW',
          style: GoogleFonts.robotoMono(
            fontWeight: FontWeight.bold,
            letterSpacing: 2.0,
            fontSize: 16,
            color: Colors.white.withValues(alpha: 0.8),
          ),
        ),
        actions: [
           IconButton(
            icon: const Icon(Icons.chat, color: Colors.white70),
            onPressed: () {
               Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ChatScreen()),
              );
            },
          ),
           IconButton(
            icon: const Icon(Icons.tune, color: Colors.white70),
            tooltip: 'Device Settings',
            onPressed: () => _showDeviceSettingsSheet(isConnected),
          ),
           IconButton(
            icon: const Icon(Icons.grid_view, color: Colors.white70),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const GalleryScreen()),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: Center(
              child: _StatusPill(isConnected: isConnected, isScanning: isScanning, isConnecting: isConnecting),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F0F1A), Color(0xFF1A1A2E)],
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),

              // ========== Main Viewport ==========
              Expanded(
                flex: 4,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                      boxShadow: [
                        BoxShadow(
                          color: isConnected ? Colors.cyanAccent.withValues(alpha: 0.1) : Colors.transparent,
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Background Grid/Effect
                        if (_capturedImage == null)
                           Center(
                             child: Column(
                               mainAxisAlignment: MainAxisAlignment.center,
                               children: [
                                 Icon(
                                   Icons.remove_red_eye_outlined,
                                   size: 64,
                                   color: Colors.white.withValues(alpha: 0.2),
                                 ).animate(onPlay: (controller) => controller.repeat(reverse: true))
                                  .scale(duration: 2.seconds, begin: const Offset(1, 1), end: const Offset(1.1, 1.1))
                                  .fade(duration: 2.seconds, begin: 0.2, end: 0.5),
                                 const SizedBox(height: 16),
                                 Text(
                                   "WAITING FOR VISUAL INPUT",
                                   style: GoogleFonts.robotoMono(
                                     color: Colors.white.withValues(alpha: 0.3),
                                     fontSize: 12,
                                   ),
                                 ),
                               ],
                             ),
                           ),

                        // Image Content
                        if (_capturedImage != null)
                          _capturedImage!
                              .animate()
                              .fadeIn(duration: 500.ms)
                              .shimmer(duration: 1000.ms, color: Colors.white.withValues(alpha: 0.1)),

                        // Scan Line Effect (if scanning or loading)
                        if (isScanning || _isLoading)
                           const _ScanLine(),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // ========== Status / Info ==========
              Padding(
                 padding: const EdgeInsets.symmetric(horizontal: 20.0),
                 child: Row(
                   children: [
                     Icon(Icons.sync, color: isConnected ? Colors.greenAccent : Colors.grey, size: 16)
                       .animate(target: isConnected ? 1 : 0).rotate(duration: 2.seconds),
                     const SizedBox(width: 8),
                     Text(
                       isConnected ? "AUTO-SYNC ACTIVE (${_captureIntervalSeconds}s)" : "SYNC PAUSED",
                       style: GoogleFonts.robotoMono(color: Colors.white38, fontSize: 12),
                     ),
                   ],
                 ),
              ),

              const SizedBox(height: 12),

              // ========== AI Terminal ==========
              Expanded(
                flex: 3,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111111).withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.purpleAccent, shape: BoxShape.circle)),
                          const SizedBox(width: 8),
                          Text("AI_CORE_OUTPUT", style: GoogleFonts.robotoMono(fontSize: 10, color: Colors.purpleAccent)),
                        ],
                      ),
                      const Divider(color: Colors.white10),
                      Expanded(
                        child: SingleChildScrollView(
                          child: _isLoading
                              ? Row(
                                  children: const [
                                    Text("> PROCESSING", style: TextStyle(color: Colors.greenAccent)),
                                    SizedBox(width: 8),
                                    SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.greenAccent)),
                                  ],
                                )
                              : Text(
                                  _resultText.isEmpty ? "> System Ready." : _resultText,
                                  style: GoogleFonts.robotoMono(
                                    color: Colors.greenAccent.withValues(alpha: 0.9),
                                    fontSize: 14,
                                    height: 1.5,
                                  ),
                                ).animate(key: ValueKey(_resultText)).fadeIn(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // ========== Controls ==========
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Row(
                  children: [
                    // Manual Input
                    _CyberButton(
                      icon: Icons.upload_file,
                      label: "UPLOAD",
                      color: Colors.orangeAccent,
                      onTap: isScanning ? null : _showImageSourceActionSheet,
                    ),
                    const SizedBox(width: 16),
                    // Capture / Connect
                    Expanded(
                      child: _CyberMainButton(
                        onTap: () {
                          if (isScanning || isConnecting) return;
                          if (isConnected) {
                            context.read<BleService>().disconnect();
                          } else {
                            context.read<BleService>().scanAndConnect(context);
                          }
                        },
                        label: isScanning ? "SCANNING..." : (isConnecting ? "CONNECTING..." : (isConnected ? "DISCONNECT" : "CONNECT")),
                        color: (isScanning || isConnecting) ? Colors.amber : (isConnected ? Colors.redAccent : Colors.purpleAccent),
                        icon: isConnected ? Icons.bluetooth_disabled : Icons.bluetooth_searching,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ========== Custom Widgets ==========

class _StatusPill extends StatelessWidget {
  final bool isConnected;
  final bool isScanning;
  final bool isConnecting;

  const _StatusPill({required this.isConnected, required this.isScanning, required this.isConnecting});

  @override
  Widget build(BuildContext context) {
    Color color;
    String text;

    if (isScanning || isConnecting) {
      color = Colors.amber;
      text = isScanning ? "SCANNING" : "CONNECTING";
    } else if (isConnected) {
      color = Colors.greenAccent;
      text = "ONLINE";
    } else {
      color = Colors.redAccent;
      text = "OFFLINE";
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ).animate(onPlay: (c) => c.repeat(reverse: true)).fade(duration: 1.seconds, begin: 0.5, end: 1.0),
          const SizedBox(width: 8),
          Text(text, style: GoogleFonts.robotoMono(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

class _CyberButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _CyberButton({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Icon(icon, color: color),
      ),
    );
  }
}

class _CyberMainButton extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  final Color color;
  final IconData icon;

  const _CyberMainButton({
    required this.onTap,
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.2),
              blurRadius: 10,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 12),
            Text(
              label,
              style: GoogleFonts.robotoMono(
                color: color,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanLine extends StatefulWidget {
  const _ScanLine();

  @override
  State<_ScanLine> createState() => _ScanLineState();
}

class _ScanLineState extends State<_ScanLine> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return FractionallySizedBox(
          heightFactor: 0.05,
          widthFactor: 1.0,
          alignment: Alignment(0, _controller.value * 2 - 1),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  Colors.cyanAccent.withValues(alpha: 0.5),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
