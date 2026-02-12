/**
 * BLE 通信模块 - ClawLink-Lite 协议实现
 *
 * 功能:
 * - BLE 服务器创建与广播
 * - 图像数据传输 (分片发送)
 * - 连接状态管理
 *
 * 协议格式:
 * | Type (1B) | ID (1B) | Seq (2B) | Payload (N bytes) |
 */

#include <Arduino.h>
#include <NimBLEDevice.h>
#include "ble.h"
#include "button.h"
#include "base64.h"  // 预留: 手机端解码使用
#include "camera.h"  // 相机控制函数

// ========== 静态变量 ==========
static NimBLEServer *pServer = nullptr;              // BLE 服务器指针
static NimBLECharacteristic *pImageCharacteristic = nullptr;  // 图像传输特征
static NimBLECharacteristic *pDebugCharacteristic = nullptr;   // 调试日志特征
static volatile bool deviceConnected = false;              // 连接状态标志 (volatile needed for ISR/Task sharing)

// 调试日志开关
bool bleDebugEnabled = false;

// 外部引用
extern unsigned long captureInterval;
extern void triggerCapture(); // 在 firmware.ino 中定义

/**
 * BLE 服务器回调类
 * 处理客户端连接/断开事件
 */
class MyServerCallbacks : public NimBLEServerCallbacks {
    /**
     * 连接事件
     * @param pServer 服务器指针
     * @param connInfo 连接信息 (NimBLE-Arduino 1.4.1+ 新增参数)
     */
    void onConnect(NimBLEServer* pServer, NimBLEConnInfo& connInfo) override {
        deviceConnected = true;
        Serial.println("[BLE] Client connected (Callback Fired)");

        // ========== [优化] 请求更新连接参数以提高稳定性 ==========
        // 参数说明:
        // - minInterval: 最小连接间隔 = 12 * 1.25ms = 15ms (快速响应)
        // - maxInterval: 最大连接间隔 = 24 * 1.25ms = 30ms (平衡功耗和速度)
        // - latency: 0 (不跳过连接事件，保证数据传输稳定)
        // - timeout: 800 * 10ms = 8000ms = 8秒 (足够传输大图像，防止超时断连)
        Serial.println("[BLE] Requesting optimized connection parameters...");
        pServer->updateConnParams(
            connInfo.getConnHandle(),
            12,   // minInterval: 15ms
            24,   // maxInterval: 30ms
            0,    // latency: 0 (保证稳定性)
            800   // timeout: 8秒 (防止大图像传输超时)
        );
        Serial.println("[BLE] Connection parameters updated");
    }

    /**
     * 断开事件
     * 断开后自动重新进入广播模式，等待重连
     * @param pServer 服务器指针
     * @param connInfo 连接信息 (NimBLE-Arduino 1.4.1+ 新增参数)
     * @param reason 断开原因码 (NimBLE-Arduino 1.4.1+ 新增参数)
     */
    void onDisconnect(NimBLEServer* pServer, NimBLEConnInfo& connInfo, int reason) override {
        deviceConnected = false;
        Serial.printf("[BLE] Client disconnected (Callback Fired) - Reason: %d\n", reason);
        // 重新广播，使设备可被发现
        NimBLEDevice::startAdvertising();
    }
};

/**
 * 特征写入回调
 * 处理来自手机的指令
 */
class MyCommandCallbacks : public NimBLECharacteristicCallbacks {
    void onWrite(NimBLECharacteristic *pCharacteristic, NimBLEConnInfo& connInfo) override {
        std::string value = pCharacteristic->getValue();
        Serial.print("[BLE] Received command: ");
        for (size_t i = 0; i < value.length(); i++) {
            Serial.printf("%02X ", value[i]);
        }
        Serial.println();

        if (value.length() > 0) {
            // 解析指令
            // 格式: "I:15000" (设置间隔) 或 "C:1" (立即拍照)
            String cmdStr = String(value.c_str());

            if (cmdStr.startsWith("I:")) {
                // 设置间隔
                int interval = cmdStr.substring(2).toInt();
                if (interval >= 1000) { // 最小 1秒
                    captureInterval = interval;
                    Serial.printf("[BLE] Set capture interval to %d ms\n", captureInterval);
                }
            } else if (cmdStr.startsWith("C:")) {
                // 立即拍照
                Serial.println("[BLE] Triggering immediate capture");
                triggerCapture();
            } else if (cmdStr.startsWith("OFF")) {
                // 远程关机指令
                Serial.println("[BLE] Remote shutdown command received");

                // LED 急促闪烁提示
                pinMode(21, OUTPUT);
                for(int i=0; i<6; i++) {
                    digitalWrite(21, !digitalRead(21));
                    delay(100);
                }
                digitalWrite(21, HIGH); // 确保灭灯 (GPIO 21 High = LED Off)

                // 稍微延时等待 BLE 缓冲区发送完毕 (虽然不保证)
                delay(200);

                Serial.println("[BLE] Entering deep sleep...");

                // 配置唤醒源：GPIO 0 (BOOT键) 低电平唤醒
                // 1ULL << 0 corresponds to GPIO 0
                esp_sleep_enable_ext1_wakeup(1ULL << 0, ESP_EXT1_WAKEUP_ANY_LOW);

                esp_deep_sleep_start();
            } else if (cmdStr.startsWith("RST")) {
                // 远程重启指令 (相当于按 RESET 按钮)
                Serial.println("[BLE] Remote reset command received");

                // LED 快闪提示
                pinMode(21, OUTPUT);
                for(int i=0; i<4; i++) {
                    digitalWrite(21, !digitalRead(21));
                    delay(80);
                }

                // 稍微延时等待 BLE 响应发送
                delay(100);

                Serial.println("[BLE] Restarting...");
                esp_restart();
            } else if (cmdStr.startsWith("CAM:")) {
                // 相机参数设置命令
                // 格式: "CAM:EXP=200" 或 "CAM:BRIGHT=1" 或 "CAM:WB=1"
                String param = cmdStr.substring(4);
                int eqPos = param.indexOf('=');
                if (eqPos != -1) {
                    String key = param.substring(0, eqPos);
                    int value = param.substring(eqPos + 1).toInt();

                    if (key == "EXP" && value >= 0 && value <= 1200) {
                        cameraSetExposure(value);
                        Serial.printf("[BLE] Set exposure=%d\n", value);
                    } else if (key == "GAIN" && value >= 0 && value <= 30) {
                        cameraSetGain(value);
                        Serial.printf("[BLE] Set gain=%d\n", value);
                    } else if (key == "BRIGHT" && value >= -2 && value <= 2) {
                        cameraSetBrightness(value);
                        Serial.printf("[BLE] Set brightness=%d\n", value);
                    } else if (key == "CONT" && value >= -2 && value <= 2) {
                        cameraSetContrast(value);
                        Serial.printf("[BLE] Set contrast=%d\n", value);
                    } else if (key == "SAT" && value >= -2 && value <= 2) {
                        cameraSetSaturation(value);
                        Serial.printf("[BLE] Set saturation=%d\n", value);
                    } else if (key == "WB" && value >= 0 && value <= 4) {
                        cameraSetWhiteBalance(value);
                        Serial.printf("[BLE] Set white balance=%d\n", value);
                    } else {
                        Serial.println("[BLE] Invalid camera parameter or value");
                    }
                } else {
                    Serial.println("[BLE] Invalid camera command format");
                }
            } else if (cmdStr.startsWith("DBG:")) {
                // 调试日志开关命令
                // 格式: "DBG:1" (开) 或 "DBG:0" (关)
                int enable = cmdStr.substring(4).toInt();
                bleDebugEnabled = (enable == 1);
                Serial.printf("[BLE] Debug logging %s\n", bleDebugEnabled ? "ENABLED" : "DISABLED");

                // 立即发送一条测试日志确认功能正常
                if (bleDebugEnabled) {
                    bleSendDebugLog("[DEBUG] BLE Debug logging started!\n");
                }
            } else {
                // 兼容旧协议: 收到任何其他写入都触发拍照
                Serial.println("[BLE] Unknown command, triggering capture (legacy)");
                triggerCapture();
            }
        }
    }
};

/**
 * BLE 初始化
 *
 * 初始化流程:
 * 1. 初始化 BLE 设备 (设置设备名)
 * 2. 创建 BLE 服务器
 * 3. 设置连接回调
 * 4. 创建服务和一个特征 (图像传输)
 * 5. 启动广播
 */
void bleInit() {
    // ========== 初始化 BLE ==========
    // 设置设备名，手机端扫描时可见
    NimBLEDevice::init("Eye-Claw");

    // 获取设备的广播对象
    NimBLEDevice::setPower(ESP_PWR_LVL_P9);  // 提高发射功率: +9dBm (Max) 以增强稳定性

    // ========== 创建服务器 ==========
    pServer = NimBLEDevice::createServer();
    pServer->setCallbacks(new MyServerCallbacks());  // 注册连接回调

    // ========== 创建服务 ==========
    // 使用自定义 UUID
    NimBLEService *pService = pServer->createService(BLE_SERVICE_UUID);

    // ========== 创建图像传输特征 ==========
    // NOTIFY: 服务器可向客户端推送数据
    pImageCharacteristic = pService->createCharacteristic(
        BLE_IMAGE_CHAR_UUID,
        NIMBLE_PROPERTY::NOTIFY
    );

    // ========== 创建指令接收特征 ==========
    // WRITE: 客户端可写入数据
    NimBLECharacteristic *pCommandCharacteristic = pService->createCharacteristic(
        BLE_COMMAND_CHAR_UUID,
        NIMBLE_PROPERTY::WRITE
    );
    pCommandCharacteristic->setCallbacks(new MyCommandCallbacks());

    // ========== 创建调试日志特征 ==========
    pDebugCharacteristic = pService->createCharacteristic(
        BLE_DEBUG_CHAR_UUID,
        NIMBLE_PROPERTY::NOTIFY
    );

    // ========== 启动服务 ==========
    pService->start();

    // ========== 配置广播参数 ==========
    NimBLEAdvertising *pAdvertising = NimBLEDevice::getAdvertising();

    // 尝试最简单的配置，让库自动处理
    // 只要名字够短，就能和 UUID 一起塞进广播包
    // "Eye-Claw" (8) + UUID (16) + Headers (4) + Flags (3) = 31 bytes (正好满!)
    // 为了保险，我们把名字缩短一点，或者只广播 UUID

    // 方案: 使用自动模式，不手动设置 Data
    pAdvertising->addServiceUUID(BLE_SERVICE_UUID);

    // 显式开启扫描响应 (如果库支持自动处理)
    // 注意: NimBLE 1.4.1 可能没有 setScanResponse(bool)，但默认行为应该够智能
    // pAdvertising->setScanResponse(true); // 既然报错就不加这行

    pAdvertising->start();

    Serial.println("[BLE] Initialized, advertising as 'Eye-Claw'");
}

/**
 * 获取 BLE 连接状态
 * @return true 已连接, false 未连接
 */
bool bleIsConnected() {
    return deviceConnected;
}

/**
 * BLE 心跳 (预留功能)
 * 可选实现定期发送心跳包，保持连接活跃
 */
void bleHeartbeat() {
    // TODO: 实现心跳包发送
    // 示例: 每 30 秒发送心跳数据
}

/**
 * 发送图像数据 (分片传输)
 *
 * 由于 BLE MTU 限制 (默认 512 字节)，大图像需要分片发送
 * 每包格式: [Seq High (1B)] [Seq Low (1B)] [Image Data (500B max)]
 * 结束标记: [0xFF, 0xFF]
 *
 * @param data   图像数据缓冲区
 * @param length 图像数据长度
 */
void bleSendImage(uint8_t* data, size_t length) {
    // 检查连接状态
    if (!deviceConnected || !pImageCharacteristic) {
        Serial.println("[BLE] Not connected or no characteristic");
        return;
    }

    Serial.printf("[BLE] Sending %d bytes...\n", length);

    // ========== 分片发送 ==========
    // iOS MTU limit: ~185 bytes total, ~158 bytes ATT payload
    // Use 150-byte chunks to be safe (150 + 3 header = 153 bytes total)
    // This ensures compatibility with iOS's automatic MTU negotiation
    const size_t CHUNK_SIZE = 150;
    size_t sent = 0;
    uint16_t seq = 0;

    while (sent < length) {
        size_t chunk = min(CHUNK_SIZE, length - sent);

        // 2-byte sequence allows up to 65535 packets * 240 bytes = ~15MB
        if (seq > 65000) {
             Serial.println("[BLE] Warning: Image too large (seq overflow)!");
        }

        // 构建数据包: [Type(1B) | Seq High(1B) | Seq Low(1B) | Payload(N)]
        // Type: 0x01 = image data, 0xFF = end marker
        uint8_t packet[chunk + 3];
        packet[0] = 0x01;  // Type: image data
        packet[1] = (seq >> 8) & 0xFF; // Seq High
        packet[2] = seq & 0xFF;        // Seq Low
        memcpy(packet + 3, data + sent, chunk);

        // 发送数据
        pImageCharacteristic->setValue(packet, chunk + 3);
        pImageCharacteristic->notify();

        sent += chunk;
        seq++;

        // iOS需要更长的处理时间，增加延迟到40ms
        // 这确保iOS有足够时间处理每个BLE通知
        delay(40);
    }

    // ========== 发送结束标记 ==========
    uint8_t endPacket[2] = {0xFF, 0xFF};
    pImageCharacteristic->setValue(endPacket, 2);
    pImageCharacteristic->notify();

    Serial.printf("[BLE] Sent %d packets, done\n", seq);
}

/**
 * 发送调试日志
 * @param log 日志字符串
 */
void bleSendDebugLog(const char* log) {
    // 检查开关和连接状态
    if (!bleDebugEnabled || !deviceConnected || !pDebugCharacteristic) {
        return;
    }

    // 速率限制：最小 20ms 间隔（防止 BLE 拥塞，但允许连续日志）
    static unsigned long lastSendTime = 0;
    unsigned long now = millis();
    if (now - lastSendTime < 20) {
        delay(20 - (now - lastSendTime)); // 等待而非丢弃
    }
    lastSendTime = millis();

    // 发送 UTF-8 字符串（最大 512 字节）
    size_t len = strlen(log);
    if (len > 512) len = 512;

    pDebugCharacteristic->setValue((uint8_t*)log, len);
    pDebugCharacteristic->notify();
}
