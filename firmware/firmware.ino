/**
 * Eye-Claw Firmware - 可穿戴视觉助手
 *
 * 工作流程:
 * 1. 按键触发拍照
 * 2. BLE 传输图像数据到手机
 * 3. 手机中继到 OpenClaw 云端 VLM
 *
 * 硬件: Seeed XIAO ESP32-S3 Sense
 */

#include <Arduino.h>
#include "src/camera.h"
#include "src/ble.h"
#include "src/button.h"
#include "src/debug_log.h"
#include "img_converters.h"

// 全局配置变量
unsigned long captureInterval = 8000; // 默认 8 秒（iOS 后台保活优化，原 15 秒）
unsigned long lastCaptureTime = 0;

// ========== dHash 感知哈希配置 ==========
// dHash (差异哈希) 算法: 将图像压缩到 9x8，计算相邻像素差异，生成 64 位指纹
// 汉明距离阈值: < 5 基本相同, 5-10 略有变化, > 10 明显不同
#define DHASH_HAMMING_THRESHOLD 10  // 汉明距离阈值，低于此值认为是相同场景
uint64_t lastFrameHash = 0;         // 上一帧的 dHash 指纹
bool hasLastFrameHash = false;      // 是否有上一帧的哈希值

// 状态指示 LED 引脚
// XIAO ESP32-S3 Sense 板载黄色 LED 位于 GPIO 21 (低电平有效)
// 注意: GPIO 21 也是扩展板 SD 卡的 CS 引脚。如果不使用 SD 卡，可作为 LED 使用。
#define LED_PIN 21

/**
 * 系统初始化
 * 按顺序初始化各模块: LED -> 摄像头 -> BLE -> 按键
 */
void setup() {
    // 降低 CPU 频率以省电 (240MHz -> 160MHz)
    setCpuFrequencyMhz(160);

    // 初始化串口用于调试输出
    Serial.begin(115200);
    Serial.println("[Eye-Claw] Starting...");

    // ========== LED 初始化 ==========
    pinMode(LED_PIN, OUTPUT);
    digitalWrite(LED_PIN, HIGH);  // 初始关闭 LED (共阳极，高电平=灭)

    // ========== PSRAM 检查 ==========
    Serial.printf("[Eye-Claw] PSRAM Total: %d bytes, Free: %d bytes\n",
                  ESP.getPsramSize(), ESP.getFreePsram());
    if (ESP.getPsramSize() == 0) {
        Serial.println("[Eye-Claw] ERROR: PSRAM not detected! Camera will not work!");
    }

    // ========== 摄像头初始化 ==========
    if (!cameraInit()) {
        Serial.println("[Eye-Claw] Camera init failed!");
        // 摄像头初始化失败，LED 闪烁报警 (共阳极，低电平亮)
        while (1) {
            digitalWrite(LED_PIN, LOW);   // LED 亮
            delay(500);
            digitalWrite(LED_PIN, HIGH);  // LED 灭
            delay(500);
        }
    }
    Serial.println("[Eye-Claw] Camera ready");

    // ========== BLE 初始化 ==========
    bleInit();
    Serial.println("[Eye-Claw] BLE ready");

    // ========== 按键初始化 ==========
    buttonInit();
    Serial.println("[Eye-Claw] Button ready");

    // ========== 等待 BLE 连接 ==========
    Serial.println("[Eye-Claw] Waiting for phone connection...");

    // LED 慢闪表示等待连接状态 (共阳极，低电平亮)
    // 注意：不在 setup 中阻塞，让 loop 来处理连接逻辑
    Serial.println("[Eye-Claw] Setup complete, entering loop...");
}


// button.cpp 中定义的按键标志位
extern volatile bool buttonPressed;

/**
 * 计算 dHash (差异哈希) - 感知哈希算法
 *
 * 算法步骤:
 * 1. 将 JPEG 解码为 RGB888
 * 2. 缩放到 9x8 灰度图
 * 3. 每行比较相邻像素: 左 > 右 则该位为 1
 * 4. 生成 64 位指纹 (8 行 x 8 比较 = 64 位)
 *
 * @param jpegBuf JPEG 图像数据
 * @param jpegLen JPEG 数据长度
 * @return 64 位 dHash 指纹，失败返回 0
 */
uint64_t calculateDHash(const uint8_t* jpegBuf, size_t jpegLen) {
    // VGA 分辨率: 640x480, RGB888 格式需要 640*480*3 = 921600 字节
    const int srcWidth = 640;
    const int srcHeight = 480;
    size_t rgb888Size = srcWidth * srcHeight * 3;

    // 在 PSRAM 中分配 RGB888 缓冲区
    uint8_t* rgb888 = (uint8_t*)heap_caps_malloc(rgb888Size, MALLOC_CAP_SPIRAM);
    if (rgb888 == NULL) {
        DEBUG_LOG("[dHash] Failed to allocate RGB buffer in PSRAM\n");
        return 0;
    }

    // 使用 ESP32 的 JPEG 解码器
    bool decoded = fmt2rgb888(jpegBuf, jpegLen, PIXFORMAT_JPEG, rgb888);
    if (!decoded) {
        DEBUG_LOG("[dHash] JPEG decode failed\n");
        free(rgb888);
        return 0;
    }

    // 目标: 9x8 灰度图 (9 列用于计算 8 个差异)
    const int dstWidth = 9;
    const int dstHeight = 8;
    uint8_t grayPixels[dstHeight][dstWidth];

    // 缩放并转灰度 (使用最近邻采样)
    for (int y = 0; y < dstHeight; y++) {
        for (int x = 0; x < dstWidth; x++) {
            // 计算源图像中的采样位置
            int srcX = (x * srcWidth) / dstWidth;
            int srcY = (y * srcHeight) / dstHeight;

            // RGB888 格式: 3 字节每像素 (R, G, B)
            int idx = (srcY * srcWidth + srcX) * 3;
            uint8_t r = rgb888[idx];
            uint8_t g = rgb888[idx + 1];
            uint8_t b = rgb888[idx + 2];

            // 转灰度 (标准亮度公式)
            grayPixels[y][x] = (uint8_t)(0.299 * r + 0.587 * g + 0.114 * b);
        }
    }

    // 释放 RGB 缓冲区
    free(rgb888);

    // 计算 dHash: 比较每行相邻像素
    uint64_t hash = 0;
    int bitPos = 0;
    for (int y = 0; y < dstHeight; y++) {
        for (int x = 0; x < dstWidth - 1; x++) {
            // 左边像素 > 右边像素，则该位为 1
            if (grayPixels[y][x] > grayPixels[y][x + 1]) {
                hash |= (1ULL << bitPos);
            }
            bitPos++;
        }
    }

    return hash;
}

/**
 * 计算汉明距离 (Hamming Distance)
 * 统计两个 64 位指纹中不同的位数
 *
 * @param hash1 第一个哈希值
 * @param hash2 第二个哈希值
 * @return 不同的位数 (0-64)
 */
int hammingDistance(uint64_t hash1, uint64_t hash2) {
    uint64_t diff = hash1 ^ hash2;  // XOR 找出不同的位
    int distance = 0;

    // 计算 1 的个数 (Brian Kernighan 算法)
    while (diff) {
        diff &= (diff - 1);
        distance++;
    }

    return distance;
}

/**
 * 检查帧是否与上一帧不同 (使用 dHash 感知哈希)
 *
 * @param fb 当前帧缓冲区
 * @return true 如果帧不同需要发送，false 如果相似跳过
 */
bool isFrameDifferent(camera_fb_t *fb) {
    // 第一帧，无参考
    if (!hasLastFrameHash) {
        DEBUG_LOG("[dHash] First frame\n");
        return true;
    }

    // 计算当前帧的 dHash
    uint64_t currentHash = calculateDHash(fb->buf, fb->len);
    if (currentHash == 0) {
        // 解码失败，保守起见发送
        DEBUG_LOG("[dHash] Decode failed, sending anyway\n");
        return true;
    }

    // 计算汉明距离
    int distance = hammingDistance(lastFrameHash, currentHash);
    DEBUG_LOG("[dHash] Hamming distance: %d (threshold: %d)\n", distance, DHASH_HAMMING_THRESHOLD);

    // 判断是否不同
    if (distance < DHASH_HAMMING_THRESHOLD) {
        DEBUG_LOG("[dHash] Similar frame (distance=%d), skipping\n", distance);
        return false;
    }

    DEBUG_LOG("[dHash] Different frame (distance=%d), sending\n", distance);
    return true;
}

/**
 * 更新参考帧哈希
 *
 * @param fb 当前帧缓冲区
 */
void updateFrameHash(camera_fb_t *fb) {
    uint64_t hash = calculateDHash(fb->buf, fb->len);
    if (hash != 0) {
        lastFrameHash = hash;
        hasLastFrameHash = true;
        DEBUG_LOG("[dHash] Reference hash updated: 0x%016llX\n", hash);
    }
}

// 触发拍照 (供 BLE 回调使用)
void triggerCapture() {
    buttonPressed = true;
}

/**
 * 按键触发回调 - 执行完整的拍照流程
 *
 * 流程:
 * 1. 检查 BLE 连接状态
 * 2. 调用摄像头捕获图像
 * 3. 通过 BLE 发送图像数据
 * 4. 释放图像内存
 */
void handleButtonPress() {
    // 未连接时跳过拍照
    if (!bleIsConnected()) {
        return;
    }

    DEBUG_LOG("[Capture] Starting...\n");

    // Update capture time immediately to prevent infinite loop on duplicates/errors
    lastCaptureTime = millis();

    // 唤醒摄像头 (如果使用了 PWDN)
    cameraWakeup();

    // ========== 拍照 (直接 JPEG 格式) ==========
    camera_fb_t *fb = capturePhoto();
    if (!fb) {
        DEBUG_LOG("[Capture] Failed!\n");
        return;
    }

    // 验证格式是否为 JPEG
    if (fb->format != PIXFORMAT_JPEG) {
        DEBUG_LOG("[Capture] Wrong format!\n");
        esp_camera_fb_return(fb);
        cameraSleep();
        return;
    }

    DEBUG_LOG("[Capture] JPEG %d bytes\n", fb->len);

    // ========== 查重 (Anti-Shake) - dHash 感知哈希 ==========
    // 使用 dHash 算法比较图像指纹，抗噪能力强
    if (!isFrameDifferent(fb)) {
        DEBUG_LOG("[Capture] Skipped (duplicate)\n");
        esp_camera_fb_return(fb);
        cameraSleep();
        return;
    }
    DEBUG_LOG("[Capture] Sending...\n");

    // ========== BLE 发送 (直接使用帧缓冲区) ==========
    bleSendImage(fb->buf, fb->len);

    // ========== 更新参考帧哈希 ==========
    // 使用 dHash: 只需存储一个 64 位指纹，极度节省内存
    updateFrameHash(fb);

    // ========== 释放内存 ==========
    esp_camera_fb_return(fb);   // 释放摄像头帧

    // 拍照后进入低功耗状态 (可选)
    cameraSleep();
}

/**
 * 主循环
 * - 发送 BLE 心跳 (预留功能)
 * - 检测按键触发状态
 * - 处理自动定时拍照
 */
void loop() {
    // BLE 心跳 (可选: 定期发送心跳包保持连接)
    bleHeartbeat();

    // 检查连接状态变化
    static bool lastConnected = false;
    static int ledState = 1;  // 1 = 灭, 0 = 亮
    bool currentConnected = bleIsConnected();

    if (currentConnected != lastConnected) {
        if (currentConnected) {
            Serial.println("[Eye-Claw] BLE Connected! Ready for capture.");

            // Flush camera buffer to remove stale frames from before connection
            cameraFlush();

            // 重置参考帧哈希，强制下次拍照发送（防止误判为重复）
            hasLastFrameHash = false;
            lastFrameHash = 0;
            Serial.println("[Eye-Claw] Reference hash cleared");

            digitalWrite(LED_PIN, LOW);  // LED 常亮
        } else {
            Serial.println("[Eye-Claw] BLE Disconnected! Waiting...");
        }
        lastConnected = currentConnected;
    }

    // 未连接时 LED 慢闪
    if (!currentConnected) {
        static unsigned long lastBlink = 0;
        if (millis() - lastBlink > 500) {
            ledState = !ledState;
            digitalWrite(LED_PIN, ledState ? HIGH : LOW);
            lastBlink = millis();
        }
    }

    // 只有连接后才处理业务逻辑 (或者处理关机逻辑)
    // 注意：即使未连接蓝牙，也应该允许长按关机
    if (buttonPressed) {
        buttonPressed = false;

        // 消抖延时
        delay(50);

        // 检查按键是否仍然被按住 (GPIO 0 低电平有效)
        // 如果只是瞬间的干扰，这里读到的可能是 HIGH，则忽略
        if (digitalRead(0) == LOW) {
            unsigned long pressStart = millis();
            bool isLongPress = false;

            Serial.println("[Eye-Claw] Button held, checking for long press...");

            // 循环等待按键释放或超时
            while (digitalRead(0) == LOW) {
                delay(10);
                // 长按超过 3 秒 -> 关机
                if (millis() - pressStart > 3000) {
                    isLongPress = true;
                    Serial.println("[Eye-Claw] Long press detected: Shutting down...");

                    // LED 急促闪烁提示
                    for(int i=0; i<5; i++) {
                        digitalWrite(LED_PIN, !digitalRead(LED_PIN));
                        delay(100);
                    }
                    digitalWrite(LED_PIN, HIGH); // 确保灭灯

                    // 配置唤醒源：GPIO 0 (BOOT键) 低电平唤醒
                    // 这样再次按下 BOOT 键即可重启
                    esp_sleep_enable_ext0_wakeup(GPIO_NUM_0, 0);

                    Serial.println("[Eye-Claw] Entering deep sleep. Press BOOT to wake up.");
                    esp_deep_sleep_start();
                    break;
                }
            }

            // 如果按键释放时未达到长按时间 -> 视为短按拍照
            if (!isLongPress) {
                if (currentConnected) {
                    Serial.println("[Eye-Claw] Short press: Capture");
                    handleButtonPress();
                } else {
                    Serial.println("[Eye-Claw] Short press: Not connected.");
                    // 未连接提示：慢闪一下
                    digitalWrite(LED_PIN, LOW);
                    delay(200);
                    digitalWrite(LED_PIN, HIGH);
                }
            }
        }
    }

    if (currentConnected) {
        // 处理自动定时拍照
        if (millis() - lastCaptureTime > captureInterval) {
            Serial.println("[Eye-Claw] Auto capture triggered");
            handleButtonPress(); // handleButtonPress updates lastCaptureTime
        }
    }

    delay(10);
}
