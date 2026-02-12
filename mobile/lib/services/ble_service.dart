/**
 * BLE 蓝牙服务模块
 *
 * 功能:
 * - 扫描并连接 Eye-Claw 眼镜设备
 * - 接收图像数据流 (分片重组)
 * - 管理连接状态
 *
 * 协议: ClawLink-Lite
 * - 服务 UUID: 4fafc201-1fb5-459e-8fcc-c5c9c331914b
 * - 特征 UUID: beb5483e-36e1-4688-b7f5-ea07361b26a8
 * - 数据包格式: [Seq High][Seq Low][Image Data]
 * - 结束标记: 0xFFFF
 */

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/**
 * BLE 服务类
 *
 * 职责:
 * 1. 管理蓝牙适配器状态
 * 2. 扫描设备 (扫描名: "Eye-Claw")
 * 3. 建立 GATT 连接
 * 4. 订阅 Notify 特征接收数据
 * 5. 数据分片重组
 */
class BleService with ChangeNotifier {
  BleService() {
    // 监听系统蓝牙扫描状态
    FlutterBluePlus.isScanning.listen((isScanning) {
      _isScanning = isScanning;
      notifyListeners();
    });
  }

  // ========== 连接状态 ==========
  // 当前连接的设备 (null 表示未连接)
  BluetoothDevice? _connectedDevice;

  // 扫描状态
  bool _isScanning = false;
  bool get isScanning => _isScanning;

  // 连接中状态 (扫描到设备后正在建立连接)
  bool get isConnecting => _isConnecting;

  // 扫描结果监听订阅 (需要在找到设备后取消)
  StreamSubscription<List<ScanResult>>? _scanResultsSubscription;

  // 图像传输特征 (用于接收 Notify 数据)
  BluetoothCharacteristic? _imageCharacteristic;

  // 指令传输特征 (用于发送拍照指令)
  BluetoothCharacteristic? _commandCharacteristic;

  // 调试日志特征
  BluetoothCharacteristic? _debugCharacteristic;

  /// 获取连接状态: true = 已连接, false = 未连接
  bool get isConnected => _connectedDevice != null;

  // ========== 图像接收缓冲区 ==========
  // 分片接收的图像数据临时存储
  List<int> _imageBuffer = [];

  // 是否正在接收图像 (区分开始和进行中状态)
  bool _isReceivingImage = false;

  // 上一个接收到的包序号 (用于检测丢包)
  int _lastSequence = -1;

  // 接收统计
  int _receivedPackets = 0;
  Set<int> _receivedSequences = {}; // 记录已接收的序号

  // ========== 状态流 (响应式数据) ==========
  // 连接状态流: 通知 UI 连接/断开变化
  final _connectionStateController = StreamController<bool>.broadcast();
  Stream<bool> get connectionState => _connectionStateController.stream;

  // 图像数据流: 完整的图像接收完成后发出
  final _imageDataController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get imageData => _imageDataController.stream;

  // 调试日志流
  final _debugLogController = StreamController<String>.broadcast();
  Stream<String> get debugLog => _debugLogController.stream;
  bool _debugEnabled = false;
  StreamSubscription? _debugSubscription; // 保存订阅引用

  /**
   * 扫描并连接设备
   *
   * 流程:
   * 1. 启动蓝牙扫描 (10秒超时)
   * 2. 监听扫描结果，查找 "Eye-Claw" 设备
   * 3. 找到后停止扫描，发起连接
   *
   * 设备名匹配逻辑:
   * - 精确匹配: "Eye-Claw"
   * - 前缀匹配: "Eye-Claw" 开头的任何名称
   */
  Future<void> scanAndConnect(BuildContext context) async {
    print('[BLE] scanAndConnect() called');
    
    try {
      // ========== 检查蓝牙适配器状态 ==========
      if (await FlutterBluePlus.isSupported == false) {
        print('[BLE] Bluetooth not supported on this device');
        _showError(context, '设备不支持蓝牙');
        return;
      }
      
      // 获取适配器状态 (等待蓝牙开启，超时2秒)
      try {
        await FlutterBluePlus.adapterState
            .where((s) => s == BluetoothAdapterState.on)
            .first
            .timeout(const Duration(seconds: 2));
        print('[BLE] Bluetooth adapter is ON, proceeding...');
      } catch (e) {
        print('[BLE] Bluetooth adapter is not ON (timeout)');
        _showError(context, '请开启手机蓝牙');
        return;
      }

      // ========== 请求权限 ==========
      Map<Permission, PermissionStatus> statuses;

      if (Platform.isAndroid) {
        // Android: 需要蓝牙扫描、连接和定位权限
        statuses = await [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.location,
        ].request();

        // 检查权限
        bool isBleGranted = statuses[Permission.bluetoothScan] == PermissionStatus.granted &&
                           statuses[Permission.bluetoothConnect] == PermissionStatus.granted;
        bool isLocationGranted = statuses[Permission.location] == PermissionStatus.granted;

        if (!isBleGranted || !isLocationGranted) {
           print('[BLE] Android permissions missing: BLE=$isBleGranted, Loc=$isLocationGranted');
           _showError(context, 'Android需要蓝牙和定位权限');
           return;
        }
      } else {
        // iOS: 只需要蓝牙权限 (Info.plist 已配置)
        // 注意: iOS 的 Permission.bluetooth 对应 CBManager 权限
        statuses = await [Permission.bluetooth].request();

        if (statuses[Permission.bluetooth] != PermissionStatus.granted) {
           print('[BLE] iOS Bluetooth permission not granted');
           _showError(context, '请授予蓝牙权限');
           return;
        }
      }

      // ========== 检查定位服务 (仅 Android 需要) ==========
      if (Platform.isAndroid) {
        bool locationServiceEnabled = await Permission.location.serviceStatus.isEnabled;
        if (!locationServiceEnabled) {
          print('[BLE] Location services are disabled');
          _showError(context, '请开启手机定位服务(GPS)');
          return;
        }
      }

      print('[BLE] All permissions granted, location service enabled, starting scan...');

      // ========== 启动扫描 ==========
      // timeout: 扫描超时时间 (防止永久扫描耗电)
      // FlutterBluePlus 1.36+ 使用静态方法
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
      print('[BLE] Scan started');

      // ========== 监听扫描结果 ==========
      // scanResults 是静态流，会持续推送扫描到的设备
      _scanResultsSubscription = FlutterBluePlus.scanResults.listen((results) {
        print('[BLE] Scan results received: ${results.length} devices');

        // 如果已经在连接中，忽略新的扫描结果
        if (_isConnecting) {
          print('[BLE] Connection in progress, ignoring scan results');
          return;
        }

        // 遍历扫描到的设备列表
        for (ScanResult result in results) {
          String deviceName = result.device.platformName;

          // 匹配逻辑: 1. 匹配名称 OR 2. 匹配 Service UUID
          bool nameMatches = deviceName.toLowerCase().contains('eye-claw');
          bool uuidMatches = result.advertisementData.serviceUuids.any((uuid) =>
              uuid.toString().toLowerCase() == '4fafc201-1fb5-459e-8fcc-c5c9c331914b');

          // Debug Log: 打印所有扫描到的设备，方便排查
          if (deviceName.isNotEmpty) {
             print('[BLE] Scanned: "$deviceName" (ID: ${result.device.remoteId}) - UUID Match: $uuidMatches');
          }

          if (nameMatches || uuidMatches) {
            print('[BLE] Found Eye-Claw device! Name: $deviceName, ID: ${result.device.remoteId}');

            // 停止扫描并立即取消监听，防止重复触发
            FlutterBluePlus.stopScan();
            _scanResultsSubscription?.cancel();
            _scanResultsSubscription = null;

            // 发起连接
            _connectToDevice(result.device);
            return;  // 直接返回，避免多次连接
          }
        }
      });
    } catch (e, stackTrace) {
      print('[BLE] Error in scanAndConnect: $e');
      print('[BLE] Stack trace: $stackTrace');
    }
  }

  /**
   * 连接 BLE 设备
   *
   * 流程:
   * 1. 建立 GATT 连接
   * 2. 发现服务 (Discover Services)
   * 3. 查找图像传输特征
   * 4. 启用 Notify 监听
   *
   * @param device 要连接的蓝牙设备
   */
  // 当设备断开时自动更新状态
  BluetoothDevice? _deviceToReconnect; // 保存设备引用用于重连
  Timer? _reconnectTimer; // 重连定时器
  bool _isConnecting = false; // 连接互斥锁，防止多个连接同时进行
  StreamSubscription<BluetoothConnectionState>? _connectionStateSubscription; // 连接状态监听订阅

  /**
   * 连接 BLE 设备
   */
  Future<void> _connectToDevice(BluetoothDevice device) async {
    // ========== 防止重复连接 ==========
    if (_isConnecting) {
      print('[BLE] ⚠️ Connection already in progress, skipping...');
      return;
    }

    // ========== 取消之前的重连定时器 ==========
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    // ========== 取消之前的连接状态监听 (防止重复订阅) ==========
    await _connectionStateSubscription?.cancel();
    _connectionStateSubscription = null;

    _isConnecting = true; // 设置连接锁
    print('[BLE] ========== Starting connection (lock acquired) ==========');

    try {
      // 保存设备引用用于断开后重连
      _deviceToReconnect = device;

      // ========== 监听连接状态变化 (在连接前注册) ==========
      print('[BLE] Registering connection state listener...');
      _connectionStateSubscription = device.connectionState.listen((state) {
        print('[BLE] ========== Connection state changed: $state ==========');
        if (state == BluetoothConnectionState.disconnected) {
          print('[BLE] ✗ Device disconnected!');
          print('[BLE] Possible reasons: timeout, out of range, or system killed connection');
          _connectedDevice = null;
          _imageCharacteristic = null;
          _commandCharacteristic = null;
          _debugCharacteristic = null;
          _connectionStateController.add(false);
          notifyListeners();

          // 自动重连逻辑
          if (_deviceToReconnect != null && !_isConnecting) {
            print('[BLE] Auto-reconnect scheduled in 5 seconds...');
            _reconnectTimer?.cancel();
            _reconnectTimer = Timer(const Duration(seconds: 5), () {
              if (!_isConnecting) { // 再次检查，避免重复连接
                print('[BLE] Attempting auto-reconnect...');
                _connectToDevice(_deviceToReconnect!).catchError((e) {
                  print('[BLE] Auto-reconnect failed: $e');
                });
              }
            });
          }
        } else if (state == BluetoothConnectionState.connected) {
          print('[BLE] ✓ Connection state confirmed: CONNECTED');
          _reconnectTimer?.cancel(); // 取消重连定时器
        }
      });
      print('[BLE] ✓ State listener registered');

      // ========== 建立连接 ==========
      print('[BLE] Connecting...');

      await device.connect(
        timeout: const Duration(seconds: 35),  // 增加超时时间
      );
      print('[BLE] ✓ Connection established');

    // ========== 请求更大的 MTU 和连接优化 (Android only) ==========
    if (Platform.isAndroid) {
      print('[BLE] Requesting MTU increase...');
      try {
        // Request 512 bytes MTU (header overhead ~3-5 bytes, so effective payload ~507)
        // This allows 240-byte payload + 3-byte header = 243 bytes total
        final mtu = await device.requestMtu(512);
        print('[BLE] ✓ MTU negotiated: $mtu bytes');
      } catch (e) {
        print('[BLE] ⚠️ MTU request failed: $e (will use default)');
        // Don't fail connection if MTU negotiation fails, continue with default
      }

      print('[BLE] Requesting connection priority...');
      try {
        // HIGH priority reduces connection interval and latency
        await device.requestConnectionPriority(connectionPriorityRequest: ConnectionPriority.high);
        print('[BLE] ✓ Connection priority set to HIGH');
      } catch (e) {
        print('[BLE] ⚠️ Connection priority request failed: $e');
      }
    } else {
      print('[BLE] iOS: Using default MTU (185 bytes) and connection parameters');
    }

    // ========== 服务发现 ==========
    // discoverServices: 获取设备所有 GATT 服务
    print('[BLE] Starting service discovery...');
    List<BluetoothService> services = await device.discoverServices();
    print('[BLE] Found ${services.length} services');

    // ========== 验证并设置连接状态 ==========
    bool foundImageChar = false;
    bool foundCommandChar = false;

    // 遍历所有服务，打印信息
    for (BluetoothService service in services) {
      print('[BLE] Service UUID: ${service.uuid}');
      for (BluetoothCharacteristic char in service.characteristics) {
        String charUuid = char.uuid.toString().toLowerCase();
        print('[BLE]   Char UUID: $charUuid');

        // 匹配图像传输特征 UUID
        if (charUuid == 'beb5483e-36e1-4688-b7f5-ea07361b26a8') {
          print('[BLE]   ✓ Matched IMAGE characteristic!');
          _imageCharacteristic = char;
          foundImageChar = true;
          await char.setNotifyValue(true);
          char.lastValueStream.listen(_onImageDataReceived);
        }

        // 匹配指令特征 UUID
        if (charUuid == 'beb5483e-36e1-4688-b7f5-ea07361b26a9') {
          print('[BLE]   ✓ Matched COMMAND characteristic!');
          _commandCharacteristic = char;
          foundCommandChar = true;
        }

        // 匹配调试日志特征 UUID
        if (charUuid == 'beb5483e-36e1-4688-b7f5-ea07361b26ab') {
          print('[BLE]   ✓ Matched DEBUG characteristic!');
          _debugCharacteristic = char;
          // 订阅由 enableDebugLogs() 控制
        }
      }
    }

    // ========== 验证必要特征是否找到 ==========
    print('[BLE] Image char: ${foundImageChar ? "✓" : "✗"}');
    print('[BLE] Command char: ${foundCommandChar ? "✓" : "✗"}');

    if (!foundImageChar || !foundCommandChar) {
      print('[BLE] ✗ ERROR: Missing critical characteristics!');
      await device.disconnect();
      return;
    }

    // ========== 连接成功 - 设置状态 ==========
    print('[BLE] ✓✓✓ CONNECTION SUCCESSFUL');
    _isConnecting = false; // 释放连接锁

    // 只有服务发现成功后才设置连接状态
    _connectedDevice = device;
    _connectionStateController.add(true);

    // 通知状态变化 (刷新 UI)
    notifyListeners();

    } catch (e, stackTrace) {
      // 连接失败，释放锁
      _isConnecting = false;
      print('[BLE] ✗✗✗ Connection failed: $e');
      print('[BLE] Stack trace: $stackTrace');

      // 清理状态
      _connectedDevice = null;
      _imageCharacteristic = null;
      _commandCharacteristic = null;
      _debugCharacteristic = null;
      _connectionStateController.add(false);
      notifyListeners();

      rethrow; // 重新抛出错误
    }
  }

  /**
   * 调试日志数据接收回调
   * 接收 UTF-8 字符串
   */
  void _onDebugDataReceived(List<int> value) {
    if (value.isNotEmpty) {
      try {
        String log = String.fromCharCodes(value);
        _debugLogController.add(log);
        print('[BLE-DEBUG] $log');
      } catch (e) {
        print('[BLE] Error decoding debug log: $e');
      }
    }
  }

  /**
   * 图像数据接收回调
   *
   * 数据包格式 (新协议):
   * | Type (1B) | Seq High (1B) | Seq Low (1B) | Image Data (N bytes) |
   * Type: 0x01 = image data, 0xFF = end marker
   *
   * @param value 接收到的原始数据
   */
  void _onImageDataReceived(List<int> value) {
    if (value.length < 2) return;

    // 检测结束标记 [0xFF, 0xFF]
    if (value[0] == 0xFF && value[1] == 0xFF) {
      print('[BLE] End marker received, raw buffer size: ${_imageBuffer.length} bytes');
      print('[BLE] Received $_receivedPackets packets (sequences: ${_receivedSequences.length} unique)');

      // 丢包检测：检查是否有缺失的序号
      if (_receivedSequences.isNotEmpty) {
        int maxSeq = _receivedSequences.reduce((a, b) => a > b ? a : b);
        int expectedPackets = maxSeq + 1;
        int lostPackets = expectedPackets - _receivedSequences.length;

        if (lostPackets > 0) {
          print('[BLE] ⚠️ WARNING: $lostPackets packets lost! (Expected: $expectedPackets, Received: ${_receivedSequences.length})');

          // 找出丢失的序号
          List<int> missing = [];
          for (int i = 0; i <= maxSeq && missing.length < 10; i++) {
            if (!_receivedSequences.contains(i)) {
              missing.add(i);
            }
          }
          if (missing.isNotEmpty) {
            print('[BLE] Missing sequences: $missing${missing.length < lostPackets ? '...' : ''}');
          }
        } else {
          print('[BLE] ✓ All packets received successfully (no packet loss)');
        }
      }

      // DEBUG: Print start/end bytes to debug corruption
      if (_imageBuffer.isNotEmpty) {
          final int debugLen = _imageBuffer.length;
          final String startHex = _imageBuffer.take(10).map((e) => e.toRadixString(16).padLeft(2, '0')).join(' ');
          final String endHex = _imageBuffer.skip(debugLen > 10 ? debugLen - 10 : 0).map((e) => e.toRadixString(16).padLeft(2, '0')).join(' ');
          print('[BLE-DEBUG] Buffer Start: [$startHex]');
          print('[BLE-DEBUG] Buffer End:   [$endHex]');
      }

      if (_imageBuffer.isEmpty) {
        _isReceivingImage = false;
        return;
      }

      // 智能图像提取与修复逻辑
      // 1. 寻找最后一个 JPEG SOI (0xFF, 0xD8)
      int startIdx = -1;
      for (int i = 0; i < _imageBuffer.length - 1; i++) {
        if (_imageBuffer[i] == 0xFF && _imageBuffer[i+1] == 0xD8) {
          startIdx = i;
        }
      }

      if (startIdx == -1) {
        // 如果找不到SOI，尝试直接从头开始（也许是第一包丢了但后面数据是好的？）
        // 但通常没有SOI是无法解码的。这里保持原逻辑。
        print('[BLE] Error: No JPEG Start-Of-Image (SOI) marker found. Discarding.');
        _imageBuffer.clear();
        _isReceivingImage = false;
        return;
      }

      // 提取从 SOI 开始的数据
      List<int> validData = _imageBuffer.sublist(startIdx);
      print('[BLE] Found SOI at index $startIdx, potential size: ${validData.length}');

      // 2. 检查 JPEG EOI (0xFF, 0xD9)
      bool hasEoi = false;
      if (validData.length >= 2) {
        hasEoi = validData[validData.length - 2] == 0xFF &&
                 validData[validData.length - 1] == 0xD9;
      }

      if (!hasEoi) {
        print('[BLE] Warning: Missing JPEG End-Of-Image (EOI) marker. Appending FF D9.');
        validData.add(0xFF);
        validData.add(0xD9);
      }

      // 发送修复后的图像数据
      print('[BLE] Emitting valid image data (${validData.length} bytes)');
      _imageDataController.add(List.from(validData));

      // 清空缓冲区
      _imageBuffer.clear();
      _isReceivingImage = false;
      _receivedPackets = 0;
      _receivedSequences.clear();
      return;
    }

    // Type 必须是 0x01 (image data)
    if (value[0] != 0x01) {
      // 忽略未知包
      return;
    }

    // 数据包最小长度检查: Type(1) + Seq(2)
    if (value.length < 3) return;

    // 开始接收新图像
    if (!_isReceivingImage) {
      _isReceivingImage = true;
      _imageBuffer.clear();
      _lastSequence = -1; // 重置序号
      _receivedPackets = 0;
      _receivedSequences.clear();
      print('[BLE] Starting new image reception');
    }

    // 获取序号 (2 bytes)
    int currentSeq = (value[1] << 8) | value[2];

    // 记录接收统计
    _receivedPackets++;
    _receivedSequences.add(currentSeq);

    // 计算目标偏移量 (Payload 长度 = 150)
    // 固件端 CHUNK_SIZE = 150 (iOS 兼容)
    const int CHUNK_SIZE = 150;
    int targetOffset = currentSeq * CHUNK_SIZE;

    // 获取 Payload (跳过前3字节: Type + SeqHigh + SeqLow)
    final payload = value.sublist(3);

    // 计算所需最小缓冲区长度
    int requiredLength = targetOffset + payload.length;

    // 扩展缓冲区以容纳当前数据
    if (requiredLength > _imageBuffer.length) {
      int gap = requiredLength - _imageBuffer.length;
      // 使用 List.filled 填充 0，避免直接设置 length 导致 non-nullable 错误
      _imageBuffer.addAll(List.filled(gap, 0));
    }

    // 写入数据 (覆盖方式，支持乱序到达)
    // 使用 setRange 提高效率
    _imageBuffer.setRange(targetOffset, targetOffset + payload.length, payload);

    // 简单的丢包/乱序检测日志
    if (_lastSequence != -1) {
      if (currentSeq != _lastSequence + 1) {
         // print('[BLE] Gap/Reorder detected: last=$_lastSequence, curr=$currentSeq');
      }
    }
    _lastSequence = currentSeq;

    // 每20个包打印一次进度
    if (currentSeq % 20 == 0) {
      print('[BLE] Packet #$currentSeq written to offset $targetOffset, len: ${payload.length}');
    }
  }


  /**
   * 断开连接
   *
   * 清理资源:
   * - 断开 GATT 连接
   * - 清除设备引用
   * - 清空图像缓冲区
   * - 发送断开状态
   */
  void disconnect() {
    // 断开设备连接
    _connectedDevice?.disconnect();

    // 取消调试订阅
    _debugSubscription?.cancel();
    _debugSubscription = null;
    _debugEnabled = false;

    // 重置状态
    _connectedDevice = null;
    _imageCharacteristic = null;
    _commandCharacteristic = null;
    _debugCharacteristic = null;

    // 通知断开状态
    _connectionStateController.add(false);

    // 刷新 UI
    notifyListeners();
  }

  /**
   * 发送拍照指令
   * 发送 "C:1" 字符串
   */
  Future<void> sendCaptureCommand() async {
    print('[BLE] sendCaptureCommand() called');
    if (_commandCharacteristic == null) return;

    try {
      print('[BLE] Sending capture command "C:1"...');
      await _commandCharacteristic!.write("C:1".codeUnits, withoutResponse: false);
      print('[BLE] Capture command sent successfully');
    } catch (e) {
      print('[BLE] Error sending command: $e');
    }
  }

  /**
   * 发送远程关机指令
   * 发送 "OFF" 字符串
   */
  Future<void> shutdownRemoteDevice() async {
    print('[BLE] shutdownRemoteDevice() called');
    if (_commandCharacteristic == null) return;

    try {
      print('[BLE] Sending shutdown command "OFF"...');
      await _commandCharacteristic!.write("OFF".codeUnits, withoutResponse: false);
      print('[BLE] Shutdown command sent');

      // 可以在这里主动断开连接，或者等待设备关机导致断开
      // disconnect();
    } catch (e) {
      print('[BLE] Error sending command: $e');
    }
  }

  /**
   * 发送远程重启指令
   * 发送 "RST" 字符串，相当于按设备上的 RESET 按钮
   */
  Future<void> restartRemoteDevice() async {
    print('[BLE] restartRemoteDevice() called');
    if (_commandCharacteristic == null) return;

    try {
      print('[BLE] Sending restart command "RST"...');
      await _commandCharacteristic!.write("RST".codeUnits, withoutResponse: false);
      print('[BLE] Restart command sent');
      // 设备会重启，BLE 连接会断开
    } catch (e) {
      print('[BLE] Error sending command: $e');
    }
  }

  /**
   * 设置自动拍照间隔
   * @param intervalMs 毫秒数 (e.g. 15000)
   */
  Future<void> setCaptureInterval(int intervalMs) async {
    print('[BLE] setCaptureInterval($intervalMs) called');
    if (_commandCharacteristic == null) return;

    try {
      String cmd = "I:$intervalMs";
      print('[BLE] Sending interval command "$cmd"...');
      await _commandCharacteristic!.write(cmd.codeUnits, withoutResponse: false);
      print('[BLE] Interval command sent successfully');
    } catch (e) {
      print('[BLE] Error sending command: $e');
    }
  }

  /**
   * 设置相机参数
   * @param key 参数键 (EXP, GAIN, BRIGHT, CONT, SAT, WB)
   * @param value 参数值
   */
  Future<void> setCameraParameter(String key, int value) async {
    if (_commandCharacteristic == null) {
      print('[BLE] Cannot send camera parameter: not connected');
      return;
    }

    try {
      String cmd = "CAM:$key=$value";
      print('[BLE] Sending camera command: $cmd');
      await _commandCharacteristic!.write(cmd.codeUnits, withoutResponse: false);
      print('[BLE] Camera parameter sent successfully');
    } catch (e) {
      print('[BLE] Error sending camera parameter: $e');
    }
  }

  /**
   * 启用/禁用调试日志
   * @param enable true = 启用, false = 禁用
   */
  Future<void> enableDebugLogs(bool enable) async {
    print('[BLE] enableDebugLogs($enable) called');
    if (_commandCharacteristic == null || _debugCharacteristic == null) {
      print('[BLE] Cannot control debug logs: not connected or char not found');
      return;
    }

    try {
      // 发送命令到设备
      String cmd = enable ? "DBG:1" : "DBG:0";
      print('[BLE] Sending debug command: $cmd');
      await _commandCharacteristic!.write(cmd.codeUnits, withoutResponse: false);

      // 取消之前的订阅
      await _debugSubscription?.cancel();
      _debugSubscription = null;

      // 订阅或取消订阅 Debug Characteristic
      await _debugCharacteristic!.setNotifyValue(enable);
      if (enable) {
        _debugSubscription = _debugCharacteristic!.lastValueStream.listen(_onDebugDataReceived);
        print('[BLE] Debug characteristic subscribed');
      }

      _debugEnabled = enable;
      print('[BLE] Debug logs ${enable ? "enabled" : "disabled"}');
    } catch (e) {
      print('[BLE] Error controlling debug logs: $e');
    }
  }

  /// 清理资源
  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _connectionStateSubscription?.cancel();
    _debugSubscription?.cancel();
    disconnect();
    _connectionStateController.close();
    _imageDataController.close();
    _debugLogController.close();
    super.dispose();
  }

  /// 显示错误提示
  void _showError(BuildContext context, String message) {
    print('[BLE] Error: $message');
    // 使用 ScaffoldMessenger 显示错误提示
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    });
  }
}
