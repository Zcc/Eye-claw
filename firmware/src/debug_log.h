/**
 * 调试日志宏
 *
 * 功能:
 * - 同时输出到 Serial 和 BLE
 * - 受 bleDebugEnabled 开关控制
 */

#ifndef DEBUG_LOG_H
#define DEBUG_LOG_H

#include <Arduino.h>
#include "ble.h"

/**
 * 调试日志宏
 * 使用方法: DEBUG_LOG("Temperature: %d\n", temp);
 *
 * 自动同时输出到:
 * - Serial (始终)
 * - BLE (当 bleDebugEnabled == true 时)
 */
#define DEBUG_LOG(fmt, ...) do { \
    Serial.printf(fmt, ##__VA_ARGS__); \
    if (bleDebugEnabled) { \
        char buf[256]; \
        snprintf(buf, sizeof(buf), fmt, ##__VA_ARGS__); \
        bleSendDebugLog(buf); \
    } \
} while(0)

#endif
