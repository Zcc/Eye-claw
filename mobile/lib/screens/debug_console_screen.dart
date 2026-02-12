/**
 * 调试控制台界面
 *
 * 功能:
 * - 显示来自 ESP32 设备的实时调试日志
 * - 开关按钮控制日志传输
 * - 清除按钮清空日志
 * - 自动滚动到底部
 */

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/ble_service.dart';

class DebugConsoleScreen extends StatefulWidget {
  const DebugConsoleScreen({Key? key}) : super(key: key);

  @override
  State<DebugConsoleScreen> createState() => _DebugConsoleScreenState();
}

class _DebugConsoleScreenState extends State<DebugConsoleScreen> {
  final List<String> _logs = [];
  final ScrollController _scrollController = ScrollController();
  bool _debugEnabled = false;
  StreamSubscription<String>? _logSubscription;

  @override
  void initState() {
    super.initState();

    // 监听调试日志流
    final bleService = Provider.of<BleService>(context, listen: false);
    _logSubscription = bleService.debugLog.listen((log) {
      if (mounted) {
        setState(() {
          _logs.add(log);
          // 限制日志数量，防止内存溢出
          if (_logs.length > 500) {
            _logs.removeAt(0);
          }
        });

        // 自动滚动到底部
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
            );
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _logSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleDebug() async {
    final bleService = Provider.of<BleService>(context, listen: false);
    setState(() {
      _debugEnabled = !_debugEnabled;
    });
    await bleService.enableDebugLogs(_debugEnabled);
  }

  void _clearLogs() {
    setState(() {
      _logs.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bleService = Provider.of<BleService>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Debug Console'),
        actions: [
          // 开关按钮
          IconButton(
            icon: Icon(_debugEnabled ? Icons.stop : Icons.play_arrow),
            tooltip: _debugEnabled ? 'Stop Debug' : 'Start Debug',
            onPressed: bleService.isConnected ? _toggleDebug : null,
            color: _debugEnabled ? Colors.red : Colors.green,
          ),
          // 清除按钮
          IconButton(
            icon: const Icon(Icons.clear_all),
            tooltip: 'Clear Logs',
            onPressed: _clearLogs,
          ),
        ],
      ),
      body: Container(
        color: isDark ? Colors.black : Colors.white,
        child: Column(
          children: [
            // 状态栏
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8.0),
              color: isDark ? Colors.grey[900] : Colors.grey[200],
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Status: ${_debugEnabled ? "Running" : "Stopped"}',
                    style: TextStyle(
                      color: _debugEnabled ? Colors.green : Colors.grey,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${_logs.length} logs',
                    style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey),
                  ),
                ],
              ),
            ),
            // 日志列表
            Expanded(
              child: _logs.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.article_outlined,
                            size: 64,
                            color: Colors.grey[400],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _debugEnabled
                                ? 'Waiting for logs...'
                                : 'Press play to start debug logging',
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(8.0),
                      itemCount: _logs.length,
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.0),
                          child: Text(
                            _logs[index],
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: isDark ? Colors.green[400] : Colors.black87,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
