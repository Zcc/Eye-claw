#ifndef BLE_H
#define BLE_H

#include <NimBLEDevice.h>

// BLE UUIDs (128-bit full format)
// 使用自定义 UUID 避免与标准服务冲突
#define BLE_SERVICE_UUID        "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define BLE_IMAGE_CHAR_UUID    "beb5483e-36e1-4688-b7f5-ea07361b26a8"
#define BLE_COMMAND_CHAR_UUID  "beb5483e-36e1-4688-b7f5-ea07361b26a9"
#define BLE_DEBUG_CHAR_UUID    "beb5483e-36e1-4688-b7f5-ea07361b26ab"

void bleInit();
bool bleIsConnected();
void bleHeartbeat();
void bleSendImage(uint8_t* data, size_t length);
void bleSendDebugLog(const char* log);

extern bool bleDebugEnabled;

#endif
