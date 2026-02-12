/**
 * 摄像头模块 - OV2640 驱动配置
 *
 * 硬件: Seeed XIAO ESP32-S3 Sense 板载摄像头
 * 型号: OV2640 (2MP)
 *
 * 引脚分配 (DVP 并行接口):
 * - XCLK: 摄像头时钟输入
 * - SIOD/SIOC: SCCB (I2C) 数据/时钟
 * - Y0-Y7: 8-bit 并行数据
 * - VSYNC/HREF/PCLK: 同步信号
 */

#include <Arduino.h>
#include "camera.h"
#include "esp_intr.h"
#include "driver/gpio.h"

// ========== 相机设置缓存 (用于唤醒后恢复) ==========
static struct {
    int exposure = 200;      // 默认曝光值 (快速快门，减少运动模糊)
    int gain = 3;            // 默认增益值 (低增益，防止过曝)
    int brightness = 0;      // 默认亮度
    int contrast = 0;        // 默认对比度
    int saturation = 0;      // 默认饱和度
    int wbMode = 0;          // 默认白平衡模式 (Auto)
} cameraSettings;

// ========== 摄像头引脚定义 ==========
// Seeed XIAO ESP32-S3 Sense 摄像头接口引脚
// 参考: https://wiki.seeedstudio.com/xiao_esp32s3_camera_usage/
// GPIO映射表:
// GPIO10: XMCLK, GPIO11: DVP_Y8, GPIO12: DVP_Y7, GPIO13: DVP_PCLK
// GPIO14: DVP_Y6, GPIO15: DVP_Y2, GPIO16: DVP_Y5, GPIO17: DVP_Y3
// GPIO18: DVP_Y4, GPIO38: DVP_VSYNC, GPIO39: CAM_SCL, GPIO40: CAM_SDA
// GPIO47: DVP_HREF, GPIO48: DVP_Y9

#define PWDN_GPIO_PIN     -1  // 电源控制引脚 (不使用，-1)
#define RESET_GPIO_PIN    -1  // 复位引脚 (不使用，-1)

#define XCLK_GPIO_PIN     10  // XMCLK - 摄像头时钟 (20MHz)
#define SIOD_GPIO_PIN     40  // CAM_SDA - SCCB 数据线
#define SIOC_GPIO_PIN     39  // CAM_SCL - SCCB 时钟线

// 8-bit 并行数据总线 (DVP_Y2 ~ DVP_Y9)
#define Y9_GPIO_PIN       48  // DVP_Y9 - 数据位 9 (高位)
#define Y8_GPIO_PIN       11  // DVP_Y8 - 数据位 8
#define Y7_GPIO_PIN       12  // DVP_Y7 - 数据位 7
#define Y6_GPIO_PIN       14  // DVP_Y6 - 数据位 6
#define Y5_GPIO_PIN       16  // DVP_Y5 - 数据位 5
#define Y4_GPIO_PIN       18  // DVP_Y4 - 数据位 4
#define Y3_GPIO_PIN       17  // DVP_Y3 - 数据位 3
#define Y2_GPIO_PIN       15  // DVP_Y2 - 数据位 2 (低位)

// 同步信号
#define VSYNC_GPIO_PIN    38  // DVP_VSYNC - 垂直同步
#define HREF_GPIO_PIN     47  // DVP_HREF - 行同步
#define PCLK_GPIO_PIN     13  // DVP_PCLK - 像素时钟

// ========== 函数前向声明 ==========
void applyAllCameraSettings();

/**
 * 摄像头初始化
 *
 * 配置步骤:
 * 1. 填充 camera_config_t 结构体
 * 2. 设置引脚分配
 * 3. 配置像素格式和分辨率
 * 4. 调用 esp_camera_init() 初始化
 *
 * @return true 初始化成功, false 初始化失败
 */
bool cameraInit() {
    // 摄像头配置结构体
    camera_config_t config;

    // ========== LEDC 配置 (摄像头时钟源) ==========
    config.ledc_channel = LEDC_CHANNEL_0;  // LEDC 通道 0
    config.ledc_timer = LEDC_TIMER_0;      // LEDC 定时器 0

    // ========== 数据引脚配置 ==========
    config.pin_d0 = Y2_GPIO_PIN;
    config.pin_d1 = Y3_GPIO_PIN;
    config.pin_d2 = Y4_GPIO_PIN;
    config.pin_d3 = Y5_GPIO_PIN;
    config.pin_d4 = Y6_GPIO_PIN;
    config.pin_d5 = Y7_GPIO_PIN;
    config.pin_d6 = Y8_GPIO_PIN;
    config.pin_d7 = Y9_GPIO_PIN;

    // ========== 控制引脚配置 ==========
    config.pin_xclk = XCLK_GPIO_PIN;
    config.pin_pclk = PCLK_GPIO_PIN;
    config.pin_vsync = VSYNC_GPIO_PIN;
    config.pin_href = HREF_GPIO_PIN;
    config.pin_sccb_sda = SIOD_GPIO_PIN;
    config.pin_sccb_scl = SIOC_GPIO_PIN;
    config.pin_pwdn = PWDN_GPIO_PIN;
    config.pin_reset = RESET_GPIO_PIN;

    // ========== 时钟频率 ==========
    // XCLK = 10MHz (Lower frequency to prevent VSYNC-OVF with RGB565/VGA)
    config.xclk_freq_hz = 10000000;

    // ========== 图像格式配置 ==========
    config.pixel_format = PIXFORMAT_JPEG;    // Direct JPEG capture (prevents stack overflow)
    config.jpeg_quality = 15;                // Quality 0-63 (lower = better quality)
    config.frame_size = FRAMESIZE_VGA;       // VGA: 640x480
    config.fb_count = 2;                     // Keep double buffering

    // ========== PSRAM 配置 ==========
    config.fb_location = CAMERA_FB_IN_PSRAM;
    config.grab_mode = CAMERA_GRAB_WHEN_EMPTY;

    // ========== 初始化摄像头 ==========
    esp_err_t err = esp_camera_init(&config);
    if (err != ESP_OK) {
        // 初始化失败，输出错误码
        Serial.printf("[Camera] Init failed with error: 0x%x (", err);
        switch(err) {
            case ESP_ERR_INVALID_ARG: Serial.print("INVALID_ARG"); break;
            case ESP_ERR_NO_MEM: Serial.print("NO_MEM"); break;
            case ESP_ERR_NOT_FOUND: Serial.print("NOT_FOUND"); break;
            case ESP_ERR_NOT_SUPPORTED: Serial.print("NOT_SUPPORTED"); break;
            default: Serial.print("UNKNOWN");
        }
        Serial.println(")");
        return false;
    }

    Serial.println("[Camera] Driver initialized OK");

    // ========== 传感器设置 ==========
    // 获取传感器对象指针
    sensor_t *s = esp_camera_sensor_get();
    if (s) {
        Serial.printf("[Camera] Sensor detected, ID: 0x%02x%02x, PID: 0x%02x\n",
                      s->id.MIDH, s->id.MIDL, s->id.PID);
        // 垂直翻转 (根据实际安装方向调整)
        s->set_vflip(s, 1);
        // 水平镜像 (根据实际安装方向调整)
        s->set_hmirror(s, 1);
    } else {
        Serial.println("[Camera] ERROR: Sensor not detected! Check camera module connection.");
        return false;
    }

    Serial.println("[Camera] Init OK");

    // 应用优化的默认相机设置
    applyAllCameraSettings();
    Serial.println("[Camera] Applied optimized settings: exp=200, gain=3, wb=Auto");

    return true;
}

/**
 * 应用所有相机设置
 *
 * 功能:
 * - 禁用自动曝光和自动增益控制
 * - 应用所有缓存的手动参数
 * - 在相机初始化和唤醒后调用
 */
void applyAllCameraSettings() {
    sensor_t *s = esp_camera_sensor_get();
    if (!s) {
        Serial.println("[Camera] ERROR: Cannot get sensor for settings");
        return;
    }

    // 禁用自动控制，启用手动模式
    s->set_exposure_ctrl(s, 0);  // 禁用 AEC (自动曝光)
    s->set_gain_ctrl(s, 0);      // 禁用 AGC (自动增益)

    // 应用手动曝光和增益
    s->set_aec_value(s, cameraSettings.exposure);
    s->set_agc_gain(s, cameraSettings.gain);

    // 应用图像调整参数
    s->set_brightness(s, cameraSettings.brightness);
    s->set_contrast(s, cameraSettings.contrast);
    s->set_saturation(s, cameraSettings.saturation);

    // 白平衡设置
    if (cameraSettings.wbMode == 0) {
        s->set_whitebal(s, 1);  // 启用自动白平衡
        s->set_wb_mode(s, 0);   // Auto 模式
    } else {
        s->set_whitebal(s, 0);  // 禁用自动白平衡
        s->set_wb_mode(s, cameraSettings.wbMode);  // 手动模式
    }

    Serial.printf("[Camera] Settings applied - exp=%d, gain=%d, bright=%d, cont=%d, sat=%d, wb=%d\n",
                  cameraSettings.exposure, cameraSettings.gain, cameraSettings.brightness,
                  cameraSettings.contrast, cameraSettings.saturation, cameraSettings.wbMode);
}

/**
 * 设置曝光值 (快门速度)
 * 值越小快门越快，减少运动模糊
 * @param value 曝光值 0-1200
 */
void cameraSetExposure(int value) {
    if (value < 0 || value > 1200) {
        Serial.printf("[Camera] Invalid exposure value: %d (range: 0-1200)\n", value);
        return;
    }
    cameraSettings.exposure = value;
    applyAllCameraSettings();
}

/**
 * 设置增益值 (ISO 灵敏度)
 * 值越小噪点越少，防止过曝
 * @param value 增益值 0-30
 */
void cameraSetGain(int value) {
    if (value < 0 || value > 30) {
        Serial.printf("[Camera] Invalid gain value: %d (range: 0-30)\n", value);
        return;
    }
    cameraSettings.gain = value;
    applyAllCameraSettings();
}

/**
 * 设置亮度
 * @param value 亮度 -2 到 +2
 */
void cameraSetBrightness(int value) {
    if (value < -2 || value > 2) {
        Serial.printf("[Camera] Invalid brightness value: %d (range: -2 to +2)\n", value);
        return;
    }
    cameraSettings.brightness = value;
    applyAllCameraSettings();
}

/**
 * 设置对比度
 * @param value 对比度 -2 到 +2
 */
void cameraSetContrast(int value) {
    if (value < -2 || value > 2) {
        Serial.printf("[Camera] Invalid contrast value: %d (range: -2 to +2)\n", value);
        return;
    }
    cameraSettings.contrast = value;
    applyAllCameraSettings();
}

/**
 * 设置饱和度
 * @param value 饱和度 -2 到 +2
 */
void cameraSetSaturation(int value) {
    if (value < -2 || value > 2) {
        Serial.printf("[Camera] Invalid saturation value: %d (range: -2 to +2)\n", value);
        return;
    }
    cameraSettings.saturation = value;
    applyAllCameraSettings();
}

/**
 * 设置白平衡模式
 * @param mode 0=Auto, 1=Sunny, 2=Cloudy, 3=Office, 4=Home
 */
void cameraSetWhiteBalance(int mode) {
    if (mode < 0 || mode > 4) {
        Serial.printf("[Camera] Invalid white balance mode: %d (range: 0-4)\n", mode);
        return;
    }
    cameraSettings.wbMode = mode;
    applyAllCameraSettings();
}

/**
 * Flush the camera buffer by reading and discarding frames
 * Useful after reconnection to clear old data from the double buffer
 */
void cameraFlush() {
    Serial.println("[Camera] Flushing buffer...");
    // We use double buffering (fb_count = 2), so we need to flush at least 2 frames
    // to ensure the next capture is fresh.
    for (int i = 0; i < 2; i++) {
        camera_fb_t *fb = esp_camera_fb_get();
        if (fb) {
            esp_camera_fb_return(fb);
            Serial.printf("[Camera] Flushed frame %d\n", i + 1);
        } else {
            Serial.println("[Camera] Flush failed: no frame");
        }
        // Small delay to allow sensor to update
        delay(50);
    }
    Serial.println("[Camera] Buffer flushed");
}

/**
 * 捕获照片
 *
 * 从摄像头获取一帧图像数据
 *
 * @return camera_fb_t* 帧缓冲区指针，失败返回 nullptr
 */
camera_fb_t* capturePhoto() {
    Serial.println("[Camera] Attempting to capture frame...");

    // 检查 PSRAM 是否可用
    Serial.printf("[Camera] PSRAM available: %d bytes\n", ESP.getPsramSize());
    Serial.printf("[Camera] Free PSRAM: %d bytes\n", ESP.getFreePsram());
    Serial.printf("[Camera] Free heap: %d bytes\n", ESP.getFreeHeap());

    // 检查传感器状态
    sensor_t *s = esp_camera_sensor_get();
    if (!s) {
        Serial.println("[Camera] ERROR: Sensor not available before capture!");
        Serial.println("[Camera] Attempting camera re-initialization...");
        esp_camera_deinit();
        delay(100);
        if (!cameraInit()) {
            Serial.println("[Camera] Re-init failed!");
            return nullptr;
        }
        Serial.println("[Camera] Re-init successful, retrying capture...");
    }

    // Double buffering enabled, just get the frame
    camera_fb_t *fb = esp_camera_fb_get();
    if (!fb) {
        Serial.println("[Camera] Failed to capture - fb is NULL");
        Serial.println("[Camera] Check: 1) PSRAM enabled, 2) Camera initialized, 3) Sensor connected");
        Serial.println("[Camera] This usually means VSYNC signal issue or camera hardware problem");
        return nullptr;
    }

    Serial.printf("[Camera] Captured frame: %d bytes, format: %d, width: %d, height: %d\n",
                  fb->len, fb->format, fb->width, fb->height);
    return fb;
}

/**
 * 摄像头低功耗模式
 * 停止 XCLK 输出
 */
void cameraSleep() {
    // 停止 XCLK (LED PWM Channel 0)
    // ledc_stop(LEDC_MODE, LEDC_CHANNEL_0, 0); // ESP-IDF api changed or Arduino specific
    // Arduino ESP32 core LEDC implementation details might differ,
    // but disabling the pin or setting frequency to 0 helps.
    // For ESP32-S3 using ledcDetachPin might be cleaner if supported,
    // or just creating a low power state.

    // Simple approach: PWDN pin (if connected)
    if (PWDN_GPIO_PIN != -1) {
        digitalWrite(PWDN_GPIO_PIN, HIGH);
    }
}

/**
 * 摄像头唤醒
 */
void cameraWakeup() {
    if (PWDN_GPIO_PIN != -1) {
        digitalWrite(PWDN_GPIO_PIN, LOW);
        delay(50); // Increase stable time for sensor
    }

    // 验证传感器是否响应
    sensor_t *s = esp_camera_sensor_get();
    if (!s) {
        Serial.println("[Camera] ERROR: Sensor not responding, attempting re-init...");
        // 传感器无响应，尝试重新初始化
        esp_camera_deinit();
        delay(100);
        if (!cameraInit()) {
            Serial.println("[Camera] Re-init failed!");
            return;
        }
        Serial.println("[Camera] Re-init successful");
        return; // cameraInit already applies settings
    }

    // 等待传感器稳定后恢复设置
    delay(100);
    applyAllCameraSettings();

    // CRITICAL: Wait for sensor to stabilize after changing exposure/gain
    // OV2640 needs time to adjust analog circuits
    delay(200);

    Serial.println("[Camera] Settings restored after wakeup");
}
