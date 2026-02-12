#ifndef CAMERA_H
#define CAMERA_H

#include <esp_camera.h>

bool cameraInit();
camera_fb_t* capturePhoto();
void cameraFlush();
void cameraSleep();
void cameraWakeup();

// 相机参数控制函数
void cameraSetExposure(int value);       // 0-1200
void cameraSetGain(int value);           // 0-30
void cameraSetBrightness(int value);     // -2 to +2
void cameraSetContrast(int value);       // -2 to +2
void cameraSetSaturation(int value);     // -2 to +2
void cameraSetWhiteBalance(int mode);    // 0=Auto, 1=Sunny, 2=Cloudy, 3=Office, 4=Home

#endif
