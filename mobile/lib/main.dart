/**
 * Eye-Claw 移动端入口文件
 *
 * 应用架构:
 * - Flutter 3.x + Provider 状态管理
 * - 双服务并行: BleService (蓝牙) + ApiService (API)
 * - Material 3 设计语言
 */

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import 'config.dart';
import 'services/storage_service.dart';
import 'services/ble_service.dart';
import 'services/api_service.dart';
import 'providers/camera_settings_provider.dart';
import 'screens/home_screen.dart';

/**
 * 应用入口
 *
 * 配置全局状态管理:
 * - ChangeNotifierProvider: 为 BleService 和 ApiService 提供响应式状态
 * - MultiProvider: 支持多个状态提供者
 */
void main() async {
  // 确保 Flutter 绑定初始化
  WidgetsFlutterBinding.ensureInitialized();

  // 加载环境变量配置
  await AppConfig.initialize();

  // 使用 MultiProvider 包裹应用，提供多个服务
  runApp(
    MultiProvider(
      providers: [
        // BLE 服务: 管理蓝牙连接和数据接收
        ChangeNotifierProvider(create: (_) => BleService()),
        // API 服务: 管理图像上传和 AI 响应
        ChangeNotifierProvider(create: (_) => ApiService()),
        // Storage 服务: 管理本地数据库和文件
        ChangeNotifierProvider(create: (_) => StorageService()),
        // 相机设置: 管理相机参数和预设场景
        ChangeNotifierProxyProvider<BleService, CameraSettingsProvider>(
          create: (context) =>
              CameraSettingsProvider(context.read<BleService>()),
          update: (context, bleService, previous) =>
              previous ?? CameraSettingsProvider(bleService),
        ),
      ],
      child: const EyeClawApp(),
    ),
  );
}

/**
 * Eye-Claw 应用根组件
 *
 * StatelessWidget: 无状态组件，仅配置 UI 风格
 */
class EyeClawApp extends StatelessWidget {
  const EyeClawApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Eye-Claw', // 应用标题
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      // 首页路由
      home: const HomeScreen(),
    );
  }

  ThemeData _buildTheme() {
    final base = ThemeData.dark(useMaterial3: true);

    return base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF6200EA), // Deep Purple
        brightness: Brightness.dark,
        primary: const Color(0xFFBB86FC),
        secondary: const Color(0xFF03DAC6),
        surface: const Color(0xFF121212),
        background: const Color(0xFF121212),
      ),
      scaffoldBackgroundColor: const Color(0xFF0A0A0A), // Almost black
      textTheme: GoogleFonts.robotoMonoTextTheme(
        base.textTheme,
      ).apply(bodyColor: Colors.white, displayColor: Colors.white),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF1E1E1E),
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withOpacity(0.1)),
        ),
      ),
    );
  }
}
