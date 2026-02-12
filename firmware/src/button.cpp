/**
 * 按键模块 - BOOT 按键中断处理
 *
 * 硬件: XIAO ESP32-S3 Sense 板载 BOOT 按键 (GPIO0)
 * 触发方式: 下降沿触发 (FALLING)
 * 防抖: 200ms 软件去抖
 */

#ifndef BUTTON_H
#define BUTTON_H

#include <driver/gpio.h>  // ESP32 GPIO 驱动

// BOOT 按键 GPIO 编号
// GPIO0 既是 BOOT 按键，也是 UART 下载触发引脚
#define BUTTON_GPIO_PIN 0

// 外部变量声明: 按键按下标志位
// volatile 修饰符确保变量在中断中被正确读取
extern volatile bool buttonPressed;

// 函数声明
void buttonInit();
void handleButtonPress();

#endif  // BUTTON_H

// button.cpp
#include <Arduino.h>
#include "button.h"

// ========== 按键状态标志 ==========
// volatile: 告诉编译器此变量可能在 ISR 中被修改
volatile bool buttonPressed = false;

/**
 * 按键中断服务程序 (ISR)
 * 必须在 IRAM 中执行，确保中断响应及时
 *
 * 防抖逻辑:
 * - 记录上次按键时间
 * - 两次按键间隔小于 200ms 视为抖动，忽略
 */
void IRAM_ATTR buttonISR() {
    // static 变量: 在函数调用间保持值不变
    static unsigned long lastPress = 0;

    // 获取当前系统运行时间 (毫秒)
    unsigned long now = millis();

    // 防抖判断: 两次按键间隔 > 200ms
    if (now - lastPress > 200) {
        buttonPressed = true;  // 设置标志位，由主循环处理
        lastPress = now;      // 更新上次按键时间
        // 注意：不要在 ISR 中调用 Serial！会导致问题
    }
}

/**
 * 按键初始化
 *
 * 配置步骤:
 * 1. 设置 GPIO 为输入模式，上拉电阻使能
 * 2. 绑定中断服务程序
 * 3. 设置触发条件为下降沿 (按键按下时)
 */
void buttonInit() {
    // 设置 GPIO0 为输入模式，开启内部上拉电阻
    // INPUT_PULLUP: 引脚悬空时为高电平，按下时为低电平
    pinMode(BUTTON_GPIO_PIN, INPUT_PULLUP);

    // 绑定中断: GPIO0 -> buttonISR -> 下降沿触发
    // FALLING: 电平从高变低 (按键按下)
    attachInterrupt(BUTTON_GPIO_PIN, buttonISR, FALLING);

    Serial.println("[Button] Initialized on GPIO0 (BOOT)");
}
